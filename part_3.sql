--- Процедура 1, проверка перед выдачей
create or replace procedure check_issue(
    p_reader_id int,
    p_book_id int
)
language plpgsql
as $$
declare
    v_copy_id int;
    v_sub_id int;
    v_limit int;
    v_cnt int;
    v_debt numeric;
    v_reserved_reader int;

begin
    -- проверяем наличие свободного экземпляра
    select c.id into v_copy_id
    from copies c
    where c.book_id = p_book_id
        and c.status = 'available'
        and not exists (
            select 1
            from loans l
            where l.copy_id = c.id
                and l.return_date is null
        )
    order by c.id
    limit 1;

    if v_copy_id is null then
        raise notice 'Нет свободных экземпляров книги';
        return;
    end if;

    -- проверяем наличие действующего абонемента
    -- и свободного места в его лимите
    select s.id, t.book_limit
    into v_sub_id, v_limit
    from subscriptions s
    join subscription_types t on t.id = s.type_id
    where s.reader_id = p_reader_id
        and s.status = 'active'
        and current_date between s.start_date and s.end_date
    order by (
        t.book_limit - (
            select count(*)
            from loans l
            where l.subscription_id = s.id
                and l.return_date is null
        )
    ) desc, s.id
    limit 1;

    if v_sub_id is null then
        raise notice 'Нет активного абонемента';
        return;
    end if;

    -- считаем количество книг на руках по абонементу
    select count(*) into v_cnt
    from loans
    where subscription_id = v_sub_id
        and return_date is null;

    -- проверяем задолженность читателя
    select coalesce(sum(f.amount - f.paid_amount), 0)
    into v_debt
    from fines f
    join loans l on l.id = f.loan_id
    where l.reader_id = p_reader_id;

    if v_debt > 0 then
        raise notice 'Есть неоплаченные штрафы: % руб.', v_debt;
        return;
    end if;

    -- проверяем первого читателя в очереди бронирования
    select reader_id into v_reserved_reader
    from reservations
    where book_id = p_book_id
        and status in ('waiting', 'ready')
    order by reservation_date, id
    limit 1;

    if v_reserved_reader is not null
        and v_reserved_reader <> p_reader_id then

        raise notice 'Книга забронирована другим читателем';
        return;

    end if;

    -- все проверки пройдены
    raise notice 'Можно выдать. Экземпляр: %, абонемент: %',
        v_copy_id, v_sub_id;
end;
$$;

--- Процедура 2, автоматическое начисление штрафов

create or replace procedure update_fines()
language plpgsql
as $$
declare
    rec record;
	
begin
    -- рассчитываем штрафы за просроченные книги
    insert into fines (
        loan_id,
        amount,
        paid_amount,
        calculation_date
    )
    select
        id,
        (coalesce(return_date, current_date) - due_date) * 10,
        0,
        current_date
    from loans
    where coalesce(return_date, current_date) > due_date

    -- если штраф уже существует, обновляем его сумму
    on conflict (loan_id)
    do update set
        amount = greatest(fines.amount, excluded.amount),
        calculation_date = current_date;

    -- блокируем абонементы с задолженностью более 500 рублей
    update subscriptions
    set status = 'blocked'
    where status = 'active'
        and id in (
            select l.subscription_id
            from loans l
            join fines f on f.loan_id = l.id
            group by l.subscription_id
            having sum(f.amount - f.paid_amount) > 500
        );

    -- выводим список непогашенных штрафов
    for rec in (
        select
            r.full_name,
            b.title,
            f.amount,
            f.paid_amount,
            f.amount - f.paid_amount as debt
        from fines f
        join loans l on l.id = f.loan_id
        join readers r on r.id = l.reader_id
        join copies c on c.id = l.copy_id
        join books b on b.id = c.book_id
        where f.amount - f.paid_amount > 0
        order by debt desc
    )
    loop
        raise notice
            'Читатель: %, книга: %, штраф: %, оплачено: %, долг: %',
            rec.full_name,
            rec.title,
            rec.amount,
            rec.paid_amount,
            rec.debt;
    end loop;

    raise notice 'Расчёт штрафов завершён';
end;
$$;