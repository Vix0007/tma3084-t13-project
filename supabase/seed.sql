-- Seed data for the dev project (supabase db reset locally, or paste into the SQL editor once).
-- No real customer data. Staff accounts are NOT created here: see setup_staff.sql.

insert into public.vans (plate_no, model, seats, status, photo_url) values
  ('QSA 1234 B', 'Toyota Hiace 2023',   12, 'ACTIVE',      null),
  ('QSB 5678 B', 'Foton View CS2 2024', 18, 'ACTIVE',      null),
  ('QSC 2468 B', 'Toyota Hiace 2024',   12, 'ACTIVE',      null),
  ('QSD 1357 B', 'Foton View CS2 2025', 18, 'MAINTENANCE', null)
on conflict (plate_no) do nothing;

-- FR-10 (Izzan) owns pricing; this is one starting rule so bookings can reference it.
insert into public.pricing_rules (pricing_type, rate, driver_addon_fee, effective_from)
select 'PER_TRIP', 350.00, 150.00, '2026-12-01 00:00+08'
where not exists (select 1 from public.pricing_rules);

-- Destinations. is_popular = the AI fallback list (FR-AI-01 AC5). area values are the only areas the
-- ai-proxy accepts. Rows marked [confirm] are placeholders to check with the client before the demo.
insert into public.destinations (name, area, category, description, is_featured, is_popular) values
  ('Bako National Park',          'Kuching',   'nature',  'Jungle trails, beaches and proboscis monkeys; reached by boat from Kampung Bako.', true,  true),
  ('Semenggoh Nature Reserve',    'Kuching',   'nature',  'Orangutan centre with morning and afternoon feeding times.',                    true,  true),
  ('Sarawak Cultural Village',    'Kuching',   'culture', 'Living museum of Sarawak''s ethnic houses at the foot of Mount Santubong.',     true,  true),
  ('Kuching Waterfront',          'Kuching',   'food',    'Riverside promenade near the old town, food stalls and evening views.',         false, true),
  ('Damai Beach',                 'Kuching',   'beach',   'Beach on the Santubong peninsula.',                                             false, false),
  ('Fairy Cave',                  'Bau',       'nature',  'Large limestone cave with a stairway entrance.',                                false, true),
  ('Wind Cave Nature Reserve',    'Bau',       'nature',  'Cave walkway along an underground stream.',                                     false, false),
  ('Gunung Gading National Park', 'Lundu',     'nature',  'Rainforest park known for Rafflesia flowers and waterfalls.',                   false, true),
  ('Pandan Beach',                'Lundu',     'beach',   'Quiet beach popular for family day trips.',                                     false, false),
  ('Ranchan Recreational Park',   'Serian',    'family',  'Waterfalls and picnic area near Serian town.',                                  false, true),
  ('Serian Market',               'Serian',    'food',    'Local produce and Bidayuh food. [confirm]',                                     false, false),
  ('Benak (tidal bore) viewing',  'Sri Aman',  'nature',  'Tidal bore on the Batang Lupar river. [confirm best dates]',                    false, true),
  ('Samarahan Waterfront',        'Samarahan', 'family',  'Riverside park in Kota Samarahan. [confirm]',                                   false, false),
  ('Simunjan Town',               'Simunjan',  'other',   'Home base of Van Sewa Samariang; local food and river views. [confirm]',        false, false)
on conflict (area, name) do nothing;
