-- Представление 1, популярность книг
create or replace view popular_books as

with data as (
    select
        g.id as genre_id,
        g.name as genre,
        b.id as book_id,
        b.title,
        count(l.id) as cnt
    from genres g
    join books b on b.genre_id = g.id
    join copies c on c.book_id = b.id
    join loans l on l.copy_id = c.id
    where l.issue_date >= current_date - interval '1 year'
    group by g.id, g.name, b.id, b.title
),
rated as (
    select *,
        row_number() over (
            partition by genre_id
            order by cnt desc, book_id
        ) as rn
    from data
)
select genre, title, cnt, rn
from rated
where rn <= 5;

select * from popular_books order by genre, rn;

-- Представление 2, активность читателей

create or replace view reader_activity as

with books_cnt as (
    select
        reader_id,
        count(*) as cnt
    from loans
    where issue_date >= current_date - interval '1 month'
    group by reader_id
),
events_cnt as (
    select
        ev.reader_id,
        count(*) as cnt
    from event_visits ev
    join events e on e.id = ev.event_id
    where e.event_date >= current_date - interval '1 month'
        and e.event_date <= current_timestamp
        and ev.attended = true
    group by ev.reader_id
)
select
    r.id,
    r.full_name,
    coalesce(b.cnt, 0) as books_cnt,
    coalesce(e.cnt, 0) as events_cnt
from readers r
left join books_cnt b on b.reader_id = r.id
left join events_cnt e on e.reader_id = r.id;

select *
from reader_activity
order by books_cnt desc, events_cnt desc;

-- Представление 3, идеальная полка

create or replace view ideal_shelf as
with data as (
    select b.id as book_id, b.title, g.id as genre_id, g.name as genre, count(l.id) as cnt
    from books b
    join genres g on g.id = b.genre_id
    left join copies c on c.book_id = b.id
    left join loans l on l.copy_id = c.id and l.issue_date >= current_date - interval '1 year'
    group by b.id, b.title, g.id, g.name
),
stats as (
    select *, sum(cnt) over (partition by genre_id) as genre_cnt from data
    ),
rated as (
    select *,
        dense_rank() over (order by genre_cnt desc, genre_id) as genre_rank,
        row_number() over (partition by genre_id order by cnt desc, book_id) as book_rank
    from stats
)
select book_id, title, genre, cnt, genre_cnt, genre_rank, book_rank,
    case
        when genre_rank <= 5 then 'A'
        when genre_rank <= 10 then 'B'
        when genre_rank <= 15 then 'C'
        else 'D'
    end as new_section,

    case
        when book_rank <= 5 then 1
        when book_rank <= 10 then 2
        when book_rank <= 15 then 3
        when book_rank <= 20 then 4
        else 5
    end as new_shelf
from rated;