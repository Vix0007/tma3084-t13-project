-- Which trip types each destination suits (FR-AI-01, STD D-04). ai-proxy gives the model the places
-- in and near the requested area that suit the trip type, so it stops inventing places.
alter table public.destinations
  add column if not exists trip_types text[] not null default '{}'
  check (trip_types <@ array['Nature', 'Family', 'Culture', 'Adventure', 'Food']::text[]);
