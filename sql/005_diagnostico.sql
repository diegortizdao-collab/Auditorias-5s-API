-- ============================================================================
-- 005 — Modalidad "Diagnóstico"
--    Tercera modalidad de auditoría (además de Normal y Competencia), pensada
--    para cuando alguien recién se entrena en cómo auditar: usa el catálogo
--    real (planta/UET/sector) igual que una auditoría normal del mismo
--    audit_type, pero queda marcada con `es_diagnostico` para que el
--    promedio del Dashboard y de Layouts 5S la ignoren (así las ~2
--    auditorías "reales" por sector y mes mantienen coherencia con lo que
--    se viene midiendo). A diferencia de Competencia, SÍ sigue apareciendo
--    en Auditorías recientes, Historial y Plan de Acción — el objetivo es
--    que quede un registro visible marcado como práctica, no que desaparezca.
-- ============================================================================

ALTER TABLE audits ADD COLUMN IF NOT EXISTS es_diagnostico BOOLEAN NOT NULL DEFAULT false;

-- Mismo criterio que idx_audits_competencia: acelera excluir diagnóstico del
-- promedio (Dashboard/Layouts) sin penalizar el resto de las consultas.
CREATE INDEX IF NOT EXISTS idx_audits_diagnostico
    ON audits (es_diagnostico, audit_type, fecha);
