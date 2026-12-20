--- просроченные книги
select
    b.id,
    b.title,
    string_agg(a.full_name, ', ' order by a.full_name) as authors,
    g.name as genre,
    b.publication_year
from books b
join book_authors ba on ba.book_id = b.id
join authors a on a.id = ba.author_id
join genres g on g.id = b.genre_id
group by b.id, b.title, g.name, b.publication_year
order by b.title;

--- Топ 10
select a.full_name, count(l.id) as cnt
from authors a
join book_authors ba on ba.author_id = a.id
join books b on b.id = ba.book_id
join copies c on c.book_id = b.id
join loans l on l.copy_id = c.id
group by a.id, a.full_name
order by cnt desc, a.id
limit 10;

--- популярные жанры
select g.name as genre, count(l.id) as cnt
from readers r
join loans l on l.reader_id = r.id
join copies c on c.id = l.copy_id
join books b on b.id = c.book_id
join genres g on g.id = b.genre_id
where extract(year from age(current_date, r.birth_date)) < 18
group by g.id, g.name
order by cnt desc;

--- подсчет абонементов
select r.id, r.full_name, count(s.id) as cnt
from readers r
join subscriptions s on s.reader_id = r.id
where s.status = 'active' and current_date between s.start_date and s.end_date
group by r.id, r.full_name
having count(s.id) > 3
order by cnt desc, r.id;
