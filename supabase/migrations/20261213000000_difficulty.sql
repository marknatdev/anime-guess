-- Difficulty (CONTEXT: Difficulty). Every built-in question has a level: 1 ง่าย, 2 กลาง, 3 ยาก.
-- Title questions (synopsis, character, quote) carry their own level; emoji questions use series.emoji_level.
-- Players pick a level, or all levels with each game going from easy to hard (questions.js).

alter table public.series add column emoji_level smallint not null default 2 check (emoji_level between 1 and 3);
alter table public.synopses add column level smallint not null default 2 check (level between 1 and 3);
alter table public.characters add column level smallint not null default 2 check (level between 1 and 3);
alter table public.quotes add column level smallint not null default 2 check (level between 1 and 3);
alter table public.trivia add column level smallint not null default 2 check (level between 1 and 3);
alter table public.series_questions add column level smallint not null default 2 check (level between 1 and 3);

-- Levels for the seed rows, matched by ord. Only the new column is set, so no admin edit is overwritten;
-- a row an admin added keeps the default. Not logged: this is part of the seed, not an edit.
alter table public.series disable trigger log_change;
alter table public.synopses disable trigger log_change;
alter table public.characters disable trigger log_change;
alter table public.quotes disable trigger log_change;
alter table public.trivia disable trigger log_change;
alter table public.series_questions disable trigger log_change;
update public.series_questions t set level = v.l from (values (0,1),(1,1),(2,1),(3,1),(4,2),(5,1),(6,1),(7,1),(8,2),(9,2),(10,1),(11,2),(12,2),(13,2),(14,3),(15,2),(16,3),(17,3),(18,3),(19,3),(20,1),(21,1),(22,1),(23,1),(24,1),(25,2),(26,2),(27,2),(28,1),(29,1),(30,3),(31,2),(32,3),(33,2),(34,2),(35,1),(36,1),(37,1),(38,1),(39,2),(40,1),(41,1),(42,2),(43,2),(44,2),(45,2),(46,2),(47,3),(48,2),(49,3),(50,3),(51,3),(52,1),(53,1),(54,2),(55,2),(56,2),(57,2),(58,3),(59,1),(60,2),(61,3),(62,2),(63,3),(64,3),(65,2),(66,3),(67,3),(68,2),(69,1),(70,1),(71,1),(72,1),(73,2),(74,2),(75,2),(76,2),(77,3),(78,1),(79,2),(80,3),(81,2),(82,3),(83,2),(84,1),(85,1),(86,1),(87,1),(88,1),(89,2),(90,2),(91,2),(92,3),(93,2),(94,3),(95,3),(96,1),(97,1),(98,2),(99,2),(100,3),(101,2),(102,1),(103,2),(104,3),(105,3),(106,2),(107,1),(108,1),(109,2),(110,1),(111,1),(112,1),(113,2),(114,2),(115,2),(116,1),(117,3),(118,3),(119,3),(120,3),(121,2),(122,1),(123,1),(124,2),(125,2),(126,2),(127,3),(128,2),(129,3),(130,3),(131,1),(132,2),(133,1),(134,1),(135,2),(136,3),(137,2),(138,1),(139,2),(140,3),(141,3),(142,3),(143,1),(144,2),(145,2),(146,2),(147,3),(148,2),(149,2),(150,2),(151,2),(152,3),(153,3),(154,3),(155,2),(156,1),(157,1),(158,2),(159,1),(160,2),(161,2),(162,1),(163,3),(164,1),(165,2),(166,2),(167,2),(168,2),(169,3),(170,1),(171,2),(172,3),(173,3),(174,3),(175,1),(176,1),(177,1),(178,1),(179,2),(180,2),(181,2),(182,2),(183,2),(184,2),(185,3),(186,3),(187,3),(188,3),(189,1),(190,1),(191,1),(192,2),(193,2),(194,3),(195,2),(196,2),(197,2),(198,2),(199,3),(200,3),(201,2),(202,3),(203,3),(204,1),(205,1),(206,2),(207,2),(208,2),(209,1),(210,2),(211,1),(212,2),(213,2),(214,2),(215,3),(216,3),(217,3),(218,3),(219,3),(220,3),(221,2),(222,1),(223,2),(224,1),(225,1),(226,2),(227,2),(228,1),(229,1),(230,3),(231,2),(232,3),(233,1),(234,2),(235,2),(236,2),(237,2),(238,2),(239,3),(240,2),(241,3),(242,3),(243,2),(244,1),(245,1),(246,1),(247,2),(248,2),(249,1),(250,2),(251,1),(252,2),(253,3),(254,1),(255,1),(256,2),(257,1),(258,1),(259,2),(260,2),(261,2),(262,3),(263,1),(264,2),(265,3),(266,2),(267,2),(268,2),(269,2),(270,2),(271,2),(272,3),(273,1),(274,3),(275,3),(276,1),(277,1),(278,2),(279,2),(280,2),(281,2),(282,3),(283,2),(284,3),(285,3),(286,1),(287,2),(288,3),(289,3),(290,2),(291,2),(292,2),(293,3),(294,2),(295,2),(296,3),(297,1),(298,2),(299,2),(300,2),(301,1),(302,2),(303,2),(304,3),(305,2),(306,3),(307,3),(308,3),(309,1),(310,1),(311,2),(312,2),(313,3),(314,2),(315,2),(316,3),(317,1),(318,3),(319,2),(320,1),(321,3),(322,3),(323,1),(324,1),(325,1),(326,2),(327,2),(328,2),(329,3),(330,3),(331,2),(332,3),(333,2),(334,3),(335,1),(336,1),(337,2),(338,2),(339,1),(340,2),(341,2),(342,2),(343,2),(344,3),(345,1),(346,3),(347,3),(348,2),(349,1),(350,2),(351,2),(352,2),(353,2),(354,2),(355,2),(356,2),(357,2),(358,2),(359,3),(360,3),(361,3),(362,1),(363,1),(364,2),(365,1),(366,2),(367,1),(368,2),(369,2),(370,3),(371,3),(372,2),(373,2),(374,3),(375,1),(376,1),(377,2),(378,2),(379,2),(380,3),(381,3),(382,3),(383,3),(384,1),(385,1),(386,1),(387,2),(388,3),(389,2),(390,2),(391,3),(392,1),(393,1),(394,1),(395,2),(396,2),(397,2),(398,3),(399,3),(400,3),(401,3),(402,1),(403,1),(404,2),(405,2),(406,2),(407,2),(408,2),(409,3),(410,3),(411,2),(412,3),(413,3),(414,1),(415,1),(416,2),(417,3),(418,3),(419,2),(420,2),(421,2),(422,1),(423,3),(424,3),(425,3),(426,1),(427,1),(428,1),(429,2),(430,2),(431,2),(432,3),(433,1),(434,1),(435,2),(436,2),(437,1),(438,2),(439,2),(440,3),(441,1),(442,2),(443,2),(444,2),(445,2),(446,3),(447,2),(448,1),(449,2),(450,2),(451,2),(452,2),(453,3),(454,2),(455,1),(456,1),(457,2),(458,2),(459,3),(460,3),(461,3),(462,2),(463,2),(464,2),(465,3),(466,2),(467,3),(468,2),(469,1),(470,2),(471,1),(472,2),(473,2),(474,3),(475,3),(476,1),(477,2),(478,2),(479,2),(480,2),(481,3),(482,1),(483,1),(484,2),(485,3),(486,2),(487,2),(488,1),(489,1),(490,2),(491,1),(492,2),(493,3),(494,3),(495,1),(496,1),(497,2),(498,2),(499,2),(500,3),(501,2),(502,2),(503,1),(504,1),(505,2),(506,2),(507,2),(508,3),(509,1),(510,2),(511,2),(512,2),(513,2),(514,3),(515,3),(516,2),(517,1),(518,1),(519,2),(520,2),(521,3),(522,1),(523,1),(524,1),(525,2),(526,3),(527,1),(528,1),(529,2),(530,2),(531,3),(532,1),(533,2),(534,3),(535,2),(536,2),(537,2),(538,2),(539,3),(540,1),(541,2),(542,3),(543,2),(544,2),(545,3),(546,2),(547,1),(548,1),(549,2),(550,2),(551,2),(552,1),(553,2),(554,3),(555,1),(556,2),(557,2),(558,2),(559,1),(560,2),(561,2),(562,2),(563,1),(564,2),(565,3)) v(o, l) where t.ord = v.o;
update public.characters t set level = v.l from (values (0,1),(1,1),(2,1),(3,2),(4,2),(5,2),(6,1),(7,3),(8,2),(9,1),(10,3),(11,1),(12,2),(13,1),(14,1),(15,1),(16,1),(17,2),(18,2),(19,2),(20,2),(21,2),(22,3),(23,1),(24,1),(25,1),(26,2),(27,2),(28,1),(29,1),(30,3),(31,2),(32,1),(33,2),(34,2),(35,3),(36,2),(37,3),(38,2),(39,1),(40,1),(41,2),(42,2),(43,2),(44,2),(45,3),(46,2),(47,3),(48,2),(49,1),(50,2),(51,1),(52,3),(53,2),(54,2),(55,1),(56,2),(57,1),(58,3),(59,2),(60,3),(61,2),(62,2),(63,2),(64,3),(65,1),(66,3),(67,2),(68,2),(69,3),(70,2),(71,2),(72,2),(73,1),(74,2),(75,3),(76,2),(77,3),(78,1),(79,3),(80,1),(81,1),(82,2),(83,2),(84,2),(85,2)) v(o, l) where t.ord = v.o;
update public.quotes t set level = v.l from (values (0,1),(1,1),(2,1),(3,2),(4,2),(5,3),(6,2),(7,2),(8,2),(9,2),(10,2),(11,1),(12,3),(13,2),(14,2),(15,2),(16,3),(17,2),(18,2),(19,2),(20,1),(21,1),(22,2),(23,2),(24,1),(25,1),(26,1),(27,3),(28,1),(29,1),(30,3),(31,2),(32,2),(33,3)) v(o, l) where t.ord = v.o;
update public.trivia t set level = v.l from (values (0,1),(1,2),(2,3),(3,2),(4,2),(5,3),(6,2),(7,3),(8,1),(9,1),(10,1),(11,1),(12,1),(13,1),(14,1),(15,2),(16,2),(17,1),(18,1),(19,1),(20,1),(21,2),(22,2),(23,3),(24,1)) v(o, l) where t.ord = v.o;
update public.synopses t set level = v.l from (values (0,1),(1,1),(2,1),(3,2),(4,1),(5,1),(6,1),(7,1),(8,1),(9,2),(10,2),(11,2),(12,3),(13,2),(14,1),(15,2),(16,2),(17,2),(18,2),(19,2),(20,2),(21,3),(22,2),(23,2),(24,1),(25,1),(26,2),(27,3),(28,2),(29,3),(30,2),(31,1),(32,2),(33,3),(34,2),(35,2),(36,2),(37,2),(38,2),(39,3),(40,2),(41,2),(42,1),(43,1),(44,1),(45,1),(46,2),(47,2),(48,3),(49,2),(50,2),(51,2),(52,2),(53,2),(54,2),(55,2),(56,2)) v(o, l) where t.ord = v.o;
update public.series t set emoji_level = v.l from (values ('naruto',1),('onepiece',1),('dbz',1),('aot',1),('demonslayer',1),('jjk',1),('mha',2),('deathnote',1),('fma',2),('spyxfamily',1),('chainsaw',2),('hxh',2),('bleach',2),('sailormoon',1),('doraemon',1),('conan',1),('eva',2),('yourname',1),('spirited',1),('totoro',1),('haikyu',2),('slamdunk',1),('sao',2),('rezero',2),('steinsgate',3),('codegeass',2),('bebop',3),('tokyoghoul',2),('onepunch',2),('mob',3),('frieren',2),('oshinoko',2),('bocchi',3),('violet',2),('yourlie',2),('kaguya',2),('drstone',2),('bluelock',2),('konosuba',2),('gintama',2),('jojo',2),('pokemon',1),('shinchan',1),('vinland',3),('promised',2),('silentvoice',2),('madeinabyss',3),('dandadan',2),('sololeveling',2),('cote',3),('fate',2),('kaiju8',2),('apothecary',2),('sakamoto',2),('windbreaker',2),('mashle',2),('tokyorev',2),('blackclover',2)) v(k, l) where t.key = v.k;
alter table public.series enable trigger log_change;
alter table public.synopses enable trigger log_change;
alter table public.characters enable trigger log_change;
alter table public.quotes enable trigger log_change;
alter table public.trivia enable trigger log_change;
alter table public.series_questions enable trigger log_change;

-- The deck with each row's level as its last element, and EL: the emoji question's level per series.
-- Old pages ignore the extra element.
create or replace function public.solo_deck() returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'TT', (select json_object_agg(key, json_build_array(th, en) order by ord) from public.series),
    'S',  (select coalesce(json_agg(json_build_array(series_key, body, level) order by ord), '[]') from public.synopses),
    'C',  (select coalesce(json_agg(json_build_array(name, series_key, level) order by ord), '[]') from public.characters),
    'Q',  (select coalesce(json_agg(json_build_array(body, series_key, speaker, level) order by ord), '[]') from public.quotes),
    'TR', (select coalesce(json_agg(json_build_array(question, answer, distractors, note, level) order by ord), '[]') from public.trivia),
    'TRK',(select coalesce(json_agg(series_key order by ord), '[]') from public.trivia),
    'A',  (select coalesce(json_object_agg(series_key, rows order by first_ord), '{}') from (
             select series_key, min(ord) as first_ord,
                    json_agg(json_build_array(question, answer, distractors, spoiler, level) order by ord) as rows
             from public.series_questions group by series_key) a),
    'EM', (select coalesce(json_object_agg(key, emoji order by ord), '{}') from public.series where emoji is not null),
    'EL', (select coalesce(json_object_agg(key, emoji_level order by ord), '{}') from public.series where emoji is not null)
  )
$$;

-- The editor's level, 2 when it sends none. A value outside 1-3 fails the table check (23514).
create function public._level(p_row jsonb, p_field text default 'level') returns smallint
language sql immutable as $$ select coalesce(nullif(p_row ->> p_field, '')::smallint, 2) $$;

create or replace function public.deck_save(p_kind text, p_row jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  rid bigint := (p_row ->> 'id')::bigint;
begin
  perform public._require_allowed(true);
  case p_kind
  when 'series' then
    if exists (select 1 from public.series where key = p_row ->> 'key') then
      update public.series set th = public._text(p_row, 'th'), en = public._text(p_row, 'en'),
             emoji = nullif(trim(p_row ->> 'emoji'), ''), emoji_level = public._level(p_row, 'emoji_level')
       where key = p_row ->> 'key';
    else
      if coalesce(p_row ->> 'key', '') !~ '^[a-z0-9_]{2,40}$' then
        raise exception 'key must be 2-40 of a-z, 0-9, _' using errcode = '22023';
      end if;
      insert into public.series (key, th, en, emoji, emoji_level, ord)
      values (p_row ->> 'key', public._text(p_row, 'th'), public._text(p_row, 'en'), nullif(trim(p_row ->> 'emoji'), ''),
              public._level(p_row, 'emoji_level'), (select coalesce(max(ord), 0) + 1 from public.series));
    end if;
    return;
  when 'synopses' then
    if rid is null then
      insert into public.synopses (series_key, body, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.synopses));
    else
      update public.synopses set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body'),
             level = public._level(p_row) where id = rid;
    end if;
  when 'characters' then
    if rid is null then
      insert into public.characters (series_key, name, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'name'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.characters));
    else
      update public.characters set series_key = public._text(p_row, 'series_key'), name = public._text(p_row, 'name'),
             level = public._level(p_row) where id = rid;
    end if;
  when 'quotes' then
    if rid is null then
      insert into public.quotes (series_key, body, speaker, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), public._text(p_row, 'speaker'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.quotes));
    else
      update public.quotes set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body'),
             speaker = public._text(p_row, 'speaker'), level = public._level(p_row) where id = rid;
    end if;
  when 'trivia' then
    if rid is null then
      insert into public.trivia (series_key, question, answer, distractors, note, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce(trim(p_row ->> 'note'), ''), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.trivia));
    else
      update public.trivia set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row), note = coalesce(trim(p_row ->> 'note'), ''),
             level = public._level(p_row)
       where id = rid;
    end if;
  when 'series_questions' then
    if rid is null then
      insert into public.series_questions (series_key, question, answer, distractors, spoiler, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce((p_row ->> 'spoiler')::boolean, false), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.series_questions));
    else
      update public.series_questions set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row),
             spoiler = coalesce((p_row ->> 'spoiler')::boolean, false), level = public._level(p_row)
       where id = rid;
    end if;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end case;
  if rid is not null and not found then
    raise exception 'row not found' using errcode = 'P0002';
  end if;
end $$;

revoke all on function public._level(jsonb, text) from public, anon, authenticated;
