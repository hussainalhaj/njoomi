-- NJOOMI – Migration 5: built-in categories and editable templates (no family data).

insert into public.activity_categories (family_id, key, name, icon, sort_order) values
  (null, 'worship',   'العبادات',             'mosque',   1),
  (null, 'education', 'التعليم والدراسة',      'school',   2),
  (null, 'reading',   'القراءة والثقافة',      'book',     3),
  (null, 'behavior',  'السلوك والأخلاق',       'heart',    4),
  (null, 'household', 'المسؤوليات المنزلية',   'home',     5),
  (null, 'health',    'الصحة والنظافة',        'health',   6),
  (null, 'sport',     'الرياضة والنشاط',       'sport',    7),
  (null, 'other',     'أنشطة أخرى',            'star',     8)
on conflict do nothing;

insert into public.activity_templates
  (key, category_key, name, icon, kind, default_points, max_per_period, period, school_days_only,
   target_value, target_unit, prayer_key, is_mosque_bonus, sort_order) values
  ('fajr',        'worship',   'صلاة الفجر',         'prayer',   'once_daily', 10, 1, 'day', false, null, null, 'fajr',    false, 1),
  ('dhuhr',       'worship',   'صلاة الظهر',         'prayer',   'once_daily', 10, 1, 'day', false, null, null, 'dhuhr',   false, 2),
  ('asr',         'worship',   'صلاة العصر',         'prayer',   'once_daily', 10, 1, 'day', false, null, null, 'asr',     false, 3),
  ('maghrib',     'worship',   'صلاة المغرب',        'prayer',   'once_daily', 10, 1, 'day', false, null, null, 'maghrib', false, 4),
  ('isha',        'worship',   'صلاة العشاء',        'prayer',   'once_daily', 10, 1, 'day', false, null, null, 'isha',    false, 5),
  ('mosque',      'worship',   'الصلاة في المسجد',   'mosque',   'bonus',      15, 5, 'day', false, null, null, null,      true,  6),
  ('quran',       'worship',   'حفظ القرآن الكريم',  'quran',    'once_daily', 25, 1, 'day', false, null, null, null,      false, 7),
  ('homework',    'education', 'الواجبات المدرسية',  'homework', 'once_daily', 20, 1, 'day', true,  null, null, null,      false, 10),
  ('extra_study', 'education', 'الدراسة الإضافية',   'study',    'duration',   25, 2, 'day', false, 30,   'minutes', null, false, 11),
  ('reading',     'reading',   'قراءة كتاب',         'book',     'duration',   15, 1, 'day', false, 20,   'minutes', null, false, 20),
  ('story',       'reading',   'الاستماع إلى قصة',   'story',    'once_daily',  5, 1, 'day', false, null, null, null,      false, 21),
  ('behavior',    'behavior',  'حسن السلوك والأخلاق', 'heart',   'evaluated',  20, 1, 'day', false, null, null, null,      false, 30),
  ('help_parents','household', 'مساعدة الوالدين',    'help',     'once_daily', 10, 1, 'day', false, null, null, null,      false, 40),
  ('tidy_room',   'household', 'ترتيب الغرفة',       'bed',      'once_daily', 10, 1, 'day', false, null, null, null,      false, 41),
  ('tidy_toys',   'household', 'ترتيب الألعاب',      'toys',     'once_daily',  5, 1, 'day', false, null, null, null,      false, 42),
  ('brush_teeth', 'health',    'تنظيف الأسنان',      'tooth',    'multi_daily', 5, 2, 'day', false, null, null, null,      false, 50),
  ('sport',       'sport',     'ممارسة الرياضة',     'sport',    'duration',   15, 1, 'day', false, 30,   'minutes', null, false, 60)
on conflict (key) do nothing;

insert into public.reward_templates (key, name, icon, cost, sort_order) values
  ('ice_cream',    'آيس كريم',               'icecream',   100, 1),
  ('family_movie', 'اختيار فيلم العائلة',     'movie',      150, 2),
  ('game_time',    'وقت إضافي للألعاب',       'game',       150, 3),
  ('restaurant',   'وجبة من المطعم المفضل',   'restaurant', 300, 4),
  ('family_act',   'اختيار نشاط عائلي',       'family',     400, 5),
  ('new_book',     'شراء كتاب جديد',          'book',       500, 6),
  ('new_toy',      'لعبة جديدة',              'toy',        750, 7),
  ('gift',         'هدية يختارها الطفل',      'gift',      1000, 8),
  ('trip',         'رحلة ترفيهية',            'trip',      1500, 9),
  ('special',      'مكافأة خاصة',             'crown',     2000, 10)
on conflict (key) do nothing;

insert into public.achievement_templates
  (key, name, description, icon, rule_type, rule_param, threshold, bonus_points, sort_order) values
  ('star_of_day',   'نجم اليوم',       'أنجزت كل مهام اليوم',                 'sun',     'all_done_day',       null,        1,   0, 1),
  ('reading_hero',  'بطل القراءة',     '30 نشاط قراءة معتمد',                 'book',    'category_approved',  'reading',   30,  20, 2),
  ('study_hero',    'بطل الدراسة',     '30 نشاط دراسة معتمد',                 'school',  'category_approved',  'education', 30,  20, 3),
  ('manners_star',  'نجم الأخلاق',     '10 تقييمات «ممتاز» في السلوك',         'heart',   'excellent_behavior', null,        10,  20, 4),
  ('duty_star',     'نجم المسؤولية',   '30 مهمة منزلية معتمدة',               'home',    'category_approved',  'household', 30,  20, 5),
  ('week_hero',     'بطل الأسبوع',     'إنجاز نشاط واحد على الأقل 7 أيام متتالية', 'trophy', 'active_streak',  null,        7,   10, 6),
  ('persistent',    'المثابر',         'إنجاز نشاط واحد على الأقل 30 يوماً متتالياً', 'fire', 'active_streak', null,      30,  50, 7),
  ('little_reader', 'القارئ الصغير',   '5 أنشطة قراءة معتمدة',                'book',    'category_approved',  'reading',   5,    0, 8),
  ('first_reward',  'أول مكافأة',      'استبدلت نجومك بأول مكافأة',            'gift',    'first_reward',       null,        1,    0, 9),
  ('hundred',       'إنجاز 100 نشاط',  '100 نشاط معتمد',                      'medal',   'total_approved',     null,        100, 50, 10)
on conflict (key) do nothing;
