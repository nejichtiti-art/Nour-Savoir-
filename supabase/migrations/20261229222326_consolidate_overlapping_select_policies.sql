BEGIN;

DROP POLICY IF EXISTS "Eleves voient les choix publies" ON public.choix_questions;
DROP POLICY IF EXISTS "Enseignant consulte ses choix" ON public.choix_questions;
CREATE POLICY "Students and teachers read allowed choices"
ON public.choix_questions
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.questions q
    JOIN public.lecons l ON l.id = q.lecon_id
    WHERE q.id = choix_questions.question_id
      AND (
        l.statut = 'publiee'
        OR (
          l.enseignant_id = (SELECT auth.uid())
          AND EXISTS (
            SELECT 1 FROM public.profils p
            WHERE p.user_id = (SELECT auth.uid())
              AND p.role = ANY (ARRAY['enseignant'::text, 'admin'::text])
          )
        )
      )
  )
);

DROP POLICY IF EXISTS "Eleves voient les lecons publiees" ON public.lecons;
DROP POLICY IF EXISTS "Enseignant voit ses leçons" ON public.lecons;
CREATE POLICY "Students and teachers read allowed lessons"
ON public.lecons
FOR SELECT
TO authenticated
USING (
  statut = 'publiee'
  OR (
    enseignant_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1 FROM public.profils p
      WHERE p.user_id = (SELECT auth.uid())
        AND p.role = ANY (ARRAY['enseignant'::text, 'admin'::text])
    )
  )
);

DROP POLICY IF EXISTS "Eleves voient les questions publiees" ON public.questions;
DROP POLICY IF EXISTS "Enseignant consulte ses questions" ON public.questions;
CREATE POLICY "Students and teachers read allowed questions"
ON public.questions
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.lecons l
    WHERE l.id = questions.lecon_id
      AND (
        l.statut = 'publiee'
        OR (
          l.enseignant_id = (SELECT auth.uid())
          AND EXISTS (
            SELECT 1 FROM public.profils p
            WHERE p.user_id = (SELECT auth.uid())
              AND p.role = ANY (ARRAY['enseignant'::text, 'admin'::text])
          )
        )
      )
  )
);

DROP POLICY IF EXISTS "Public can read pronunciation audio catalog" ON public.pronunciation_audio;
DROP POLICY IF EXISTS "Teachers manage pronunciation audio" ON public.pronunciation_audio;
CREATE POLICY "Public can read pronunciation audio catalog"
ON public.pronunciation_audio
FOR SELECT
TO anon, authenticated
USING (true);

CREATE POLICY "Teachers insert pronunciation audio"
ON public.pronunciation_audio
FOR INSERT
TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.role = 'teacher'
  )
);

CREATE POLICY "Teachers update pronunciation audio"
ON public.pronunciation_audio
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.role = 'teacher'
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.role = 'teacher'
  )
);

CREATE POLICY "Teachers delete pronunciation audio"
ON public.pronunciation_audio
FOR DELETE
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.role = 'teacher'
  )
);

COMMIT;
