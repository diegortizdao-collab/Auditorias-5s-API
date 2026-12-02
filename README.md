# Auditorías 5S — API (Cloudflare Worker)

API para la app de Auditorías 5S de Escorial. Mismo patrón que **Confirmación
de Rutinas**: Neon (Postgres) + Cloudflare Worker como intermediario, sin
Supabase. Acá además se suma **Cloudflare R2** para las fotos de cada ítem.

No tiene login (v1) — cualquiera con la URL puede leer y escribir.

## 1. Crear la base en Neon

1. Entrá a [neon.tech](https://neon.tech) y creá un proyecto nuevo (o usá el
   mismo que ya tenés para Confirmación de Rutinas, con una base separada).
2. Copiá la **connection string** (la que empieza `postgresql://...`).
3. Corré el schema y los datos semilla contra esa base. Con `psql` instalado:
   ```bash
   psql "TU_CONNECTION_STRING" -f sql/schema.sql
   psql "TU_CONNECTION_STRING" -f sql/seed.sql
   ```
   Si no tenés `psql` a mano, se puede pegar el contenido de los dos archivos
   en el **SQL Editor** que trae el panel de Neon.

## 2. Crear el bucket de fotos (R2)

Necesitás una cuenta de Cloudflare (la misma que ya usás para Confirmación de
Rutinas sirve).

```bash
npm install
npx wrangler login
npx wrangler r2 bucket create auditorias-5s-fotos
```

## 2.1 Workers AI (sugerencia automática de acciones)

Cuando un ítem se puntúa **0 o 1**, el Worker le pide a **Cloudflare Workers
AI** (modelo `@cf/meta/llama-3.1-8b-instruct`) que redacte una acción
correctiva, usando como contexto el propio criterio de la rúbrica (qué dice
el 0/1 obtenido vs. qué dice el 5 ideal). No hace falta crear nada aparte:
usa la misma cuenta de Cloudflare y ya está declarado en `wrangler.toml`
(`[ai]` / `binding = "AI"`). El free tier diario de Workers AI alcanza de
sobra para este uso. Si por algún motivo Workers AI no responde, el puntaje
se guarda igual — la sugerencia simplemente no se genera esa vez (se puede
reintentar luego con "Regenerar" desde el frontend).

## 3. Configurar y desplegar el Worker

```bash
npx wrangler secret put DATABASE_URL
# pegar la connection string de Neon cuando lo pida
```

Editá `wrangler.toml` y poné en `ALLOWED_ORIGIN` la URL real de GitHub Pages
del frontend (la sabés después del paso de deploy del frontend — se puede
volver a este paso y actualizar).

```bash
npx wrangler deploy
```

Wrangler va a imprimir la URL del Worker, algo como:
`https://auditorias-5s-api.<tu-subdominio>.workers.dev`

Esa es la URL que hay que poner en `config.js` del frontend.

## 4. Desarrollo local

```bash
npm run dev
```

Ojo: `wrangler dev` sin flags habla con el Neon real (no hay una base local
"de prueba" en este setup, al igual que en Confirmación de Rutinas) — usar
con cuidado o crear un segundo proyecto/branch de Neon para pruebas.

## Estructura

- `src/index.js` — todas las rutas (catálogos, rúbrica, auditorías, puntajes,
  fotos, dashboard, plan de acción).
- `src/ai.js` — arma el prompt y llama a Workers AI para sugerir la acción
  correctiva de un ítem mal puntuado.
- `src/db.js` — cliente de Neon (`@neondatabase/serverless`).
- `src/utils.js` — helpers de CORS y respuestas JSON.
- `sql/schema.sql` — tablas (incluye `plan_accion`).
- `sql/002_plan_accion.sql` — migración idempotente para sumar `plan_accion`
  a una base que ya corrió `schema.sql` antes de que existiera esta
  funcionalidad. Si arrancás de cero con `schema.sql`, no hace falta correrla.
- `sql/003_estructura_real_uet.sql` — migración idempotente que corrige la
  jerarquía real Planta → UET → (Grupo opcional) → Sector, reubica los
  sectores que estaban en la planta equivocada y reasigna las auditorías ya
  cargadas para que queden consistentes con el catálogo corregido. Ver
  "Estructura Planta / UET / Sector" más abajo. Si arrancás de cero, corré
  igual `schema.sql` → `seed.sql` → `002_plan_accion.sql` → esta, en ese
  orden (el seed sigue trayendo la estructura vieja; esta migración es la
  que la deja bien).
- `sql/004_competencia.sql` — migración idempotente que suma `es_competencia`
  + los campos de encabezado a mano (`comp_planta`, `comp_uet`,
  `comp_sector`, `comp_subsector`) a `audits`, para la modalidad
  "🏆 Competencia" (ver más abajo).
- `sql/005_diagnostico.sql` — migración idempotente que suma `es_diagnostico`
  a `audits`, para la modalidad "📝 Diagnóstico" (ver más abajo).
- `sql/seed.sql` — áreas/sectores/plantas/UET/rúbricas S1-S5 (Planta, Pañol,
  Oficina) y objetivos mensuales 2026 de Planta (30 en enero → 75 en
  diciembre, lineal). Generado automáticamente desde los mismos datos ya
  usados en el preview de diseño — ver `gen_seed_sql.py` si hace falta
  regenerarlo tras un cambio de rúbrica.

## Estructura Planta / UET / Sector

Escorial tiene 2 plantas, cada una con sus UET, y cada UET con sus sectores
físicos (algunos sectores cuelgan directo de la UET, otros están agrupados
bajo un "grupo" intermedio dentro de esa UET — Soldadura en UET 4, Pintura y
Prensa en UET 5 de Suipacha):

```
Suipacha
  UET 4: Armado Gas · Armado Eléctrico · Calefones
         Soldadura: Soldadura Línea 1 · Soldadura Línea 2 · Gema
  UET 5: Pintura: Cabina de Pintura · Horno de Pirólisis · Armado de Camisas
         Prensa: LC06/Láser · Prensas y Omera · Circuito de manijas · EP04
  Matricería Suipacha (sector homónimo, sin sub-sectores por ahora)
  Mantenimiento Suipacha: Taller · Pañol

25 de Mayo
  UET 1: Línea 1 Cocinas · Línea 2 Cocinas · Línea 3 Cocinas · Prearmado
  UET 2: Welding · Enlozado · Gema
  UET 3: Corte · Estampado
  Matricería 25 de Mayo (sector homónimo, sin sub-sectores por ahora)
  Mantenimiento 25 de Mayo: Taller · Pañol
```

Esto vive en 3 tablas: `plantas` → `uets` (`planta_id`) → `uet_grupos`
(`uet_id`, opcional) → `uet_sectores` (`uet_id` + `grupo_id` opcional +
`planta_id` denormalizado). El `grupo_id` es puramente organizativo — el
sector sigue siendo la unidad que se audita (para poder controlar mejor las
acciones correctivas cuando la UET es grande), no se audita a nivel grupo.

## Endpoints

| Método | Ruta | Uso |
|---|---|---|
| GET | `/catalogos` | áreas/sectores, plantas → UET (con sus grupos) → sectores |
| GET | `/rubrica/:tipo` | rúbrica S1-S5 de `planta`/`panol`/`oficina` |
| GET | `/auditorias` | listado (filtros: tipo, planta_id, uet_id, uet_sector_id, area_id, sector_id, estado, desde, hasta, limit) |
| POST | `/auditorias` | crea auditoría |
| GET | `/auditorias/:id` | detalle completo (header + puntajes + fotos + acciones por ítem) |
| PUT | `/auditorias/:id` | actualiza encabezado / cierra (`estado`) |
| PUT | `/auditorias/:id/puntajes/:itemId` | guarda puntaje + comentario de un ítem (si el puntaje es 0 o 1, dispara la sugerencia de IA y la devuelve en `accion_sugerida`) |
| POST | `/auditorias/:id/puntajes/:itemId/fotos` | sube una foto (binario) |
| GET | `/fotos/:key` | sirve una foto desde R2 |
| DELETE | `/fotos/:id` | borra una foto |
| GET | `/dashboard` | radar (promedio de % por categoría), puntaje total (promedio), evolución mensual y comparativo por sector/UET/planta (todo como PROMEDIO de las auditorías que matchean el segmentador, **excluyendo** `es_competencia` y `es_diagnostico`). Filtros: tipo, planta_id, uet_id, uet_sector_id, `anio` (año puntual, o se omite / `todos` para promediar todos los años), `mes` (1-12, o se omite / `todos` para todos los meses) |
| GET | `/plan-accion` | lista acciones (IA + manuales) de todas las auditorías (filtros: estado, `pendientes=1` [abierta + en_proceso, todo lo no cerrado], audit_type, planta_id, `uet_id`, uet_sector_id, area_id, sector_id, `anio`, `mes`, audit_id, `exclude_audit_id`, limit; excluye por defecto `es_competencia`) |
| POST | `/plan-accion` | crea una acción manual (`audit_id` + `descripcion` requeridos; opcionales: `rubric_item_id`, `audit_score_id`, `responsable`, `fecha_compromiso`) |
| PUT | `/plan-accion/:id` | actualiza una acción (descripcion, responsable, fecha_compromiso, fecha_cierre, estado: `abierta`/`en_proceso`/`cerrada`) |
| POST | `/plan-accion/:id/regenerar` | vuelve a pedirle a la IA una sugerencia para esa misma acción (solo acciones de origen IA) |
| GET | `/competencia` | indicadores de la "🏆 Competencia" anual — radar + puntaje total + comparativo por subsector, de las auditorías con `es_competencia=true` (totalmente aparte del Dashboard habitual). Filtros: tipo, `anio`, `subsector` |
| GET | `/layouts` | para Layouts 5S: promedio del mes por `uet_sector_id` de una planta (excluye `es_competencia` y `es_diagnostico`), más el objetivo real de ese mes/tipo desde `monthly_targets` (75 si no hay fila). Filtros requeridos: `planta_id`, `anio`, `mes` |

`POST /auditorias` acepta además `es_competencia` y `es_diagnostico`
(mutuamente excluyentes) para marcar la modalidad — ver "Modalidades" más
abajo.

## Modalidades (`es_competencia` / `es_diagnostico`)

Además de la auditoría normal, `audits` admite dos flags booleanos
mutuamente excluyentes:

- **`es_competencia`** — competencia anual entre sectores/subsectores. El
  encabezado de ubicación se completa a mano (`comp_planta`, `comp_uet`,
  `comp_sector`, `comp_subsector`), no viene del catálogo. Queda **afuera**
  de `/auditorias` (Historial), `/plan-accion` y del promedio de
  `/dashboard` y `/layouts` — tiene su propio endpoint `/competencia`.
- **`es_diagnostico`** — auditoría de práctica (para entrenarse en cómo
  auditar), con el catálogo real igual que una normal. Queda **excluida**
  del promedio de `/dashboard` y `/layouts` (para no alterar las ~2
  auditorías reales por sector/mes), pero a diferencia de Competencia **sí
  sigue apareciendo** en `/auditorias` (Historial) y `/plan-accion` — el
  objetivo es dejar un registro visible marcado como práctica, no que
  desaparezca.

Toda la lógica fue probada end-to-end contra Postgres local (schema + seed +
flujo completo crear→puntuar→cerrar→dashboard, y el plan de acción:
sugerencia automática en puntaje 0/1 con Workers AI ausente localmente sin
romper nada, alta/edición/cierre de acciones manuales, filtros, y el ciclo
completo de "abrir auditoría nueva sobre un sector con acciones pendientes →
revisarlas y puntuar → verlas cerradas") antes de la entrega.

## El ciclo de mejora: Plan de Acción ↔ próxima auditoría

Cuando se abre una auditoría nueva sobre un sector que ya tuvo acciones
correctivas sin cerrar (de cualquier auditoría anterior de ese mismo
sector), el frontend consulta `GET /plan-accion?pendientes=1&...` con los
filtros de ubicación de la auditoría recién creada, **antes** de mostrar el
formulario. Si hay algo pendiente, primero se revisan esas acciones —lo que
cierra el círculo del plan de acción con la puntuación de la auditoría
siguiente, en vez de quedar como una lista separada que nadie vuelve a
mirar.
