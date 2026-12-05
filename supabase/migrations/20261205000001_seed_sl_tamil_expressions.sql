-- Additive, idempotent seed of Sri Lankan & Jaffna Tamil conversational expressions
-- for Link To Lanka (L2L) RAG expression retrieval (pg_trgm).
-- All records are marked 'unverified' until reviewed by a native speaker.

with seed (expression, language, normalized, meaning, si, ta, en, tone, usage, example) as (
  values
  ('போயிட்டு வாறேன்', 'ta', 'போயிட்டு வாறேன்',
   'Polite Sri Lankan Tamil way of saying goodbye (literally "I will go and return").',
   'ගිහින් එන්නම්', 'போயிட்டு வாறேன்', 'I am heading off / see you later',
   'polite', 'Leaving a conversation, class, or group.',
   'Nan poyittu vaaren machan.'),
  ('வருவீனமோ', 'ta', 'வருவீனமோ',
   'Sri Lankan / Jaffna Tamil polite or plural future question ("Will you/they come?").',
   'එනවද', 'வருவீனமோ', 'Will you come? / Will they come?',
   'conversational', 'Asking classmates or peers about attending a lecture or meetup.',
   'Neenga naalaikku campus ku varuvinamo?'),
  ('விடியம்', 'ta', 'விடியம்',
   'Sri Lankan Tamil word for morning / early morning.',
   'උදේ', 'விடியம்', 'morning / early morning',
   'everyday', 'Scheduling morning lectures, labs, or meetings.',
   'Vidiyam 8 manikku lab session irukku.'),
  ('சொல்லல்ல', 'ta', 'சொல்லல்ல',
   'Sri Lankan Tamil negation meaning did not say / did not inform.',
   'කිව්වේ නෑ', 'சொல்லல்ல', 'did not tell / did not say',
   'conversational', 'Explaining someone did not share an update or announcement.',
   'Avan enakku ondrum sollalla.'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'ta', 'ஒரு வழியா முடிச்சிட்டேன்',
   'Finally managed to finish a difficult task or assignment.',
   'කොහොම හරි ඉවර කළා', 'ஒரு வழியா முடிச்சிட்டேன்', 'finally managed to finish it',
   'informal', 'Completing an assignment, lab, or project.',
   'Aama machi, oru vazhiyaa mudichitten!'),
  ('எங்கட', 'ta', 'எங்கட',
   'Sri Lankan / Jaffna Tamil possessive pronoun meaning "our" (and "ungada" for "your").',
   'අපේ', 'எங்கட', 'our',
   'conversational', 'Referring to our team, project group, or class.',
   'Engada group project ku Nimal um join aaguvinam.'),
  ('விளங்கல்ல', 'ta', 'விளங்கல்ல',
   'Sri Lankan / Jaffna Tamil expression meaning "I do not understand".',
   'තේරෙන්නේ නෑ', 'விளங்கல்ல', 'I do not understand',
   'conversational', 'Asking for clarification on a lecture topic or assignment.',
   'Enakku intha topic konjam kooda vilangalla.'),
  ('இருக்கோ', 'ta', 'இருக்கோ',
   'Sri Lankan / Jaffna Tamil interrogative asking whether something exists or is scheduled.',
   'තියෙනවද', 'இருக்கோ', 'is there / do we have',
   'conversational', 'Asking if a lecture, lab, or meeting is taking place.',
   'Machan innaikku lecture irukko?')
), ins as (
  insert into public.linguistic_expressions
    (expression, language, normalized_expression, intended_meaning, sinhala_equivalent,
     tamil_equivalent, english_meaning, tone, usage_context, example_sentence, source)
  select s.expression, s.language, s.normalized, s.meaning, s.si, s.ta, s.en, s.tone,
         s.usage, s.example, 'team-curated SL/Jaffna Tamil starter (unverified)'
  from seed s
  where not exists (select 1 from public.linguistic_expressions e
                    where e.normalized_expression = s.normalized and e.language = s.language)
  returning id
)
select count(*) from ins;

with variants (norm, variant, script) as (
  values
  ('போயிட்டு வாறேன்', 'போயிட்டு வாறேன்', 'tamil'),
  ('போயிட்டு வாறேன்', 'poyittu vaaren', 'latin'),
  ('போயிட்டு வாறேன்', 'poitu varen', 'latin'),
  ('போயிட்டு வாறேன்', 'poyitu varen', 'latin'),
  ('வருவீனமோ', 'வருவீனமோ', 'tamil'),
  ('வருவீனமோ', 'varuvinamo', 'latin'),
  ('வருவீனமோ', 'varuveenamo', 'latin'),
  ('வருவீனமோ', 'varuvinam', 'latin'),
  ('விடியம்', 'விடியம்', 'tamil'),
  ('விடியம்', 'vidiyam', 'latin'),
  ('விடியம்', 'vidiya', 'latin'),
  ('விடியம்', 'vidiyala', 'latin'),
  ('சொல்லல்ல', 'சொல்லல்ல', 'tamil'),
  ('சொல்லல்ல', 'sollalla', 'latin'),
  ('சொல்லல்ல', 'sollala', 'latin'),
  ('சொல்லல்ல', 'ondrum sollalla', 'latin'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'ஒரு வழியா முடிச்சிட்டேன்', 'tamil'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'oru vazhiyaa mudichitten', 'latin'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'oru valiya mudichiten', 'latin'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'mudinjiduchu', 'latin'),
  ('ஒரு வழியா முடிச்சிட்டேன்', 'mudinchiduchu', 'latin'),
  ('எங்கட', 'எங்கட', 'tamil'),
  ('எங்கட', 'engada', 'latin'),
  ('எங்கட', 'ungada', 'latin'),
  ('விளங்கல்ல', 'விளங்கல்ல', 'tamil'),
  ('விளங்கல்ல', 'vilangalla', 'latin'),
  ('விளங்கல்ல', 'puriyala', 'latin'),
  ('விளங்கல்ல', 'puriyalla', 'latin'),
  ('இருக்கோ', 'இருக்கோ', 'tamil'),
  ('இருக்கோ', 'irukko', 'latin'),
  ('இருக்கோ', 'irukka', 'latin')
)
insert into public.expression_variants (expression_id, variant_text, normalized_variant, script_type)
select e.id, v.variant, v.variant, v.script
from variants v
join public.linguistic_expressions e on e.normalized_expression = v.norm
on conflict (expression_id, normalized_variant) do nothing;
