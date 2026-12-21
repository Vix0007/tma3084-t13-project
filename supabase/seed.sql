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
insert into public.destinations (name, area, category, description, is_featured, is_popular, trip_types) values
  ('Bako National Park',             'Kuching', 'nature', 'Jungle trails, beaches and proboscis monkeys; reached by boat from Kampung Bako.', true, true, '{Nature,Adventure,Family}'),
  ('Semenggoh Nature Reserve',       'Kuching', 'nature', 'Orangutan centre with morning and afternoon feeding times.', true, true, '{Nature,Family}'),
  ('Sarawak Cultural Village',       'Kuching', 'culture', 'Living museum of Sarawak''s ethnic houses at the foot of Mount Santubong.', true, true, '{Culture,Family}'),
  ('Kuching Waterfront',             'Kuching', 'food', 'Riverside promenade near the old town, food stalls and evening views.', false, true, '{Food,Family,Culture}'),
  ('Damai Beach',                    'Kuching', 'beach', 'Beach on the Santubong peninsula.', false, false, '{Family,Nature}'),
  ('Kubah National Park',            'Kuching', 'nature', 'Rainforest park with waterfall trails near Matang.', false, false, '{Nature,Adventure}'),
  ('Matang Wildlife Centre',         'Kuching', 'nature', 'Wildlife rescue centre with forest trails.', false, false, '{Nature,Family}'),
  ('Kuching Wetlands National Park', 'Kuching', 'nature', 'Mangrove park; river cruises to see wildlife.', false, false, '{Nature}'),
  ('Mount Santubong',                'Kuching', 'nature', 'Steep jungle climb with rope and ladder sections.', false, false, '{Adventure}'),
  ('Borneo Highlands',               'Kuching', 'nature', 'Highland area near the border with jungle walks and views.', false, false, '{Adventure,Nature}'),
  ('Borneo Cultures Museum',         'Kuching', 'culture', 'State museum of Sarawak and Borneo cultures.', false, false, '{Culture,Family}'),
  ('Cat Museum',                     'Kuching', 'culture', 'Museum about cats in Kuching''s history and culture.', false, false, '{Culture,Family}'),
  ('Main Bazaar',                    'Kuching', 'culture', 'Old trading street of shophouses with handicraft shops.', false, false, '{Culture}'),
  ('Annah Rais Longhouse',           'Kuching', 'culture', 'Bidayuh longhouse village in Padawan.', false, false, '{Culture}'),
  ('Top Spot Food Court',            'Kuching', 'food', 'Rooftop seafood food court in the city centre.', false, false, '{Food}'),
  ('Satok Weekend Market',           'Kuching', 'food', 'Weekend market with local produce and food stalls.', false, false, '{Food,Culture}'),
  ('Kubah Ria Hawker Centre',        'Kuching', 'food', 'Hawker centre with Sarawak dishes.', false, false, '{Food}'),
  ('Jong''s Crocodile Farm',         'Kuching', 'family', 'Crocodile park and mini zoo on the Kuching-Serian road.', false, false, '{Family}'),
  ('Fairy Cave',                     'Bau', 'nature', 'Large limestone cave with a stairway entrance.', false, true, '{Nature,Adventure,Family}'),
  ('Wind Cave Nature Reserve',       'Bau', 'nature', 'Cave walkway along an underground stream.', false, false, '{Nature,Adventure,Family}'),
  ('Tasik Biru',                     'Bau', 'nature', 'Blue lake in a former gold mine.', false, false, '{Nature,Family}'),
  ('Siniawan Night Market',          'Bau', 'food', 'Weekend night market in an old wooden shophouse street.', false, false, '{Food,Culture}'),
  ('Mount Singai',                   'Bau', 'other', 'Hill with a pilgrimage path and Bidayuh villages.', false, false, '{Adventure,Culture}'),
  ('Serikin Weekend Market',         'Bau', 'food', 'Border market with Indonesian and local goods.', false, false, '{Food,Culture}'),
  ('Gunung Gading National Park',    'Lundu', 'nature', 'Rainforest park known for Rafflesia flowers and waterfalls.', false, true, '{Nature,Adventure,Family}'),
  ('Pandan Beach',                   'Lundu', 'beach', 'Quiet beach popular for family day trips.', false, false, '{Family,Nature}'),
  ('Siar Beach',                     'Lundu', 'beach', 'Beach near Lundu with chalets.', false, false, '{Family,Nature}'),
  ('Sematan Beach',                  'Lundu', 'beach', 'Long beach in Sematan town.', false, false, '{Family,Nature}'),
  ('Tanjung Datu National Park',     'Lundu', 'nature', 'Remote coastal rainforest park reached by boat from Sematan.', false, false, '{Adventure,Nature}'),
  ('Lundu Town Market',              'Lundu', 'food', 'Town market with local produce.', false, false, '{Food}'),
  ('Ranchan Recreational Park',      'Serian', 'family', 'Waterfalls and picnic area near Serian town.', false, true, '{Nature,Family}'),
  ('Serian Market',                  'Serian', 'food', 'Local produce and Bidayuh food.', false, false, '{Food,Culture}'),
  ('Benak (tidal bore) viewing',     'Sri Aman', 'nature', 'Tidal bore on the Batang Lupar river. [confirm best dates]', false, true, '{Nature,Family}'),
  ('Fort Alice',                     'Sri Aman', 'culture', 'Restored 1864 fort, now a museum.', false, false, '{Culture,Family}'),
  ('Taman Panorama Benak',           'Sri Aman', 'family', 'Riverside park for watching the tidal bore.', false, false, '{Family,Nature}'),
  ('Sri Aman Town Market',           'Sri Aman', 'food', 'Town market with local produce.', false, false, '{Food,Culture}'),
  ('Batang Ai National Park',        'Sri Aman', 'nature', 'Rainforest park reached by boat across Batang Ai lake.', false, false, '{Nature,Adventure}'),
  ('Samarahan Waterfront',           'Samarahan', 'family', 'Riverside park in Kota Samarahan. [confirm]', false, false, '{Family}'),
  ('Simunjan Town',                  'Simunjan', 'other', 'Home base of Van Sewa Samariang; local food and river views. [confirm]', false, false, '{Food}'),
  ('Simunjan Market',                'Simunjan', 'food', 'Town market with local produce and dried fish.', false, false, '{Food}'),
  ('Sebuyau Market',                 'Simunjan', 'food', 'Town market with seafood and local food.', false, false, '{Food}')
on conflict (area, name) do update set category = excluded.category, description = excluded.description,
  is_featured = excluded.is_featured, is_popular = excluded.is_popular, trip_types = excluded.trip_types;
