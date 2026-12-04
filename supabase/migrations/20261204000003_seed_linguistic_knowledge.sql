-- Seed: small hand-written starter set of Sri Lankan expressions.
-- All records are 'unverified' until reviewed by a native speaker; the pipeline
-- passes the status to Gemini so it never treats them as authoritative.
-- Idempotent: safe to re-run.

with seed (expression, language, normalized, meaning, si, ta, en, tone, usage, example) as (
  values
  ('වැඩේ ගොඩ දැම්මා', 'si', 'වැඩේ ගොඩ දැම්මා',
   'Successfully completed or managed a task, often after difficulty.',
   'වැඩේ ගොඩ දැම්මා', 'வேலையை முடிச்சிட்டேன்', 'I managed to get it done',
   'informal', 'Finishing an assignment, project or difficult task.',
   'ඔව් බං, මං වැඩේ ගොඩ දැම්මා!'),
  ('මචං', 'si', 'මචං',
   'Informal friendly address between peers, like "bro" or "dude".',
   'මචං', 'மச்சான்', 'bro / dude', 'informal', 'Addressing a friend or classmate.',
   'මචං අද lecture එක තියෙනවද?'),
  ('ela', 'si-Latn', 'ela',
   'Slang for "great / awesome / cool" (also used as an approving reaction).',
   'එල', 'சூப்பர்', 'awesome / great', 'informal', 'Reacting positively to news or plans.',
   'Ela machan, heta hamuwemu.'),
  ('semma', 'ta-Latn', 'semma',
   'Tamil slang meaning "excellent / awesome".',
   'නියමයි', 'செம்ம', 'awesome / excellent', 'informal', 'Praising something.',
   'Semma da, assignment mudinchiduchu!')
), ins as (
  insert into public.linguistic_expressions
    (expression, language, normalized_expression, intended_meaning, sinhala_equivalent,
     tamil_equivalent, english_meaning, tone, usage_context, example_sentence, source)
  select s.expression, s.language, s.normalized, s.meaning, s.si, s.ta, s.en, s.tone,
         s.usage, s.example, 'team-curated starter example (unverified)'
  from seed s
  where not exists (select 1 from public.linguistic_expressions e
                    where e.normalized_expression = s.normalized and e.language = s.language)
  returning id, normalized_expression
)
select count(*) from ins;

with variants (norm, variant, script) as (
  values
  ('වැඩේ ගොඩ දැම්මා', 'වැඩේ ගොඩ දැම්මා', 'sinhala'),
  ('වැඩේ ගොඩ දැම්මා', 'wade goda damma', 'latin'),
  ('වැඩේ ගොඩ දැම්මා', 'wada goda damma', 'latin'),
  ('වැඩේ ගොඩ දැම්මා', 'mn wade goda damma', 'latin'),
  ('වැඩේ ගොඩ දැම්මා', 'mama wade goda damma', 'latin'),
  ('වැඩේ ගොඩ දැම්මා', 'wadeh goda damma', 'latin'),
  ('මචං', 'මචං', 'sinhala'),
  ('මචං', 'machan', 'latin'),
  ('මචං', 'machang', 'latin'),
  ('මචං', 'machn', 'latin'),
  ('ela', 'ela', 'latin'),
  ('ela', 'elaa', 'latin'),
  ('semma', 'semma', 'latin'),
  ('semma', 'sema', 'latin')
)
insert into public.expression_variants (expression_id, variant_text, normalized_variant, script_type)
select e.id, v.variant, v.variant, v.script
from variants v
join public.linguistic_expressions e on e.normalized_expression = v.norm
on conflict (expression_id, normalized_variant) do nothing;
