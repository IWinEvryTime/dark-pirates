-- =====================================================================
--  Dark Pirates App: mehr Event-Sachen (je Event 1 Titel, 1 Rahmen, 1 Banner)
--  Schlicht = günstig, animiert = teuer. Nur während des Events kaufbar.
-- =====================================================================
insert into public.shop_items (id, kind, name, price, tier, event, sort) values
  ('t-rentier',      'titel',  'Rentierflüsterer',  300,  'event', 'weihnachten', 85),
  ('t-geisterstunde','titel',  'Geisterstunde',     300,  'event', 'halloween',   86),
  ('t-osterhase',    'titel',  'Osterhase',         300,  'event', 'ostern',      87),
  ('t-amor',         'titel',  'Amors Liebling',    300,  'event', 'valentin',    88),
  ('t-surf',         'titel',  'Surfprofi',         300,  'event', 'sommer',      89),

  ('r-schnee',       'rahmen', 'Schneekristall',    400,  'event', 'weihnachten', 65),
  ('r-hexe',         'rahmen', 'Hexenkessel',       3000, 'event', 'halloween',   66),
  ('r-eierschale',   'rahmen', 'Eierschale',        400,  'event', 'ostern',      67),
  ('r-rosenranke',   'rahmen', 'Rosenranke',        400,  'event', 'valentin',    68),
  ('r-sonne',        'rahmen', 'Sonnenglut',        3000, 'event', 'sommer',      69),

  ('b-schnee',       'banner', 'Schneegestöber',    3000, 'event', 'weihnachten', 65),
  ('b-kuerbis',      'banner', 'Kürbisfeld',        500,  'event', 'halloween',   66),
  ('b-kueken',       'banner', 'Küken-Parade',      500,  'event', 'ostern',      67),
  ('b-herzen',       'banner', 'Herzregen',         3000, 'event', 'valentin',    68),
  ('b-palmen',       'banner', 'Palmenstrand',      500,  'event', 'sommer',      69)
on conflict (id) do update set kind = excluded.kind, name = excluded.name, price = excluded.price,
  tier = excluded.tier, event = excluded.event, sort = excluded.sort;
