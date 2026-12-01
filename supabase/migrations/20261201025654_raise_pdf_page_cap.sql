-- Page count is only a rough stand-in for how long the model's reply will be:
-- a light program can run past 10 pages and still fit the output cap. A file
-- that is too much fails as a whole when its reply is cut off, and the app
-- warns about that above 10 pages.
alter table public.ai_import_limits alter column max_pdf_pages set default 20;

update public.ai_import_limits set max_pdf_pages = 20;
