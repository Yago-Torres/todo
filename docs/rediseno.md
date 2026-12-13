# Rediseño de Tom (hub con mundo de vóxeles)

Diseño cerrado el 13/12/2026. El plan completo, con todas las decisiones y las maquetas, está en el documento
«Rediseño de Tom: lo decidido y el plan» (Claude Docs). El código de las maquetas (plantillas, motor
`bloque-vox.js`, zorro y scripts de montaje) está en `~/backups/rediseno-tom-2026-12-13/`; `monta-todo.py`
vuelve a montar todas las páginas.

## Decisiones que tocan este repo

- Un solo mundo para la web y la app: una página three.js (`mundo.html`, fase 2) que la web sirve tal cual y Tom
  mete en un `WKWebView`. El estado le llega en JSON y devuelve los toques.
- three.js r128 en `static/three-0.128.0.min.js` (dependencia aprobada el 13/12).
- Letras del hub: cifras y títulos en Big Shoulders Display 800, texto en Work Sans (OFL). En
  `static/fuentes/` (latin y latin-ext, woff2); sus `@font-face` entran con la pantalla nueva de Hoy (fase 1).
- Hub: rejilla de 4 columnas, espaciado medio (10/14/22), esquinas suaves (16/26), cifras de 52 px; blanco y
  negro con el musgo solo en lo vivo.
- Mundo: paleta «Tierra rica», cielo según la hora real y el zorro como mascota (sustituye a `mascota.js`).

## Fases

0. Preparación: three.js y las letras (hecho el 13/12).
1. El hub: Hoy a tu manera (Yago, 13/12: «tengo que poder crear gráficas nuevas de las secciones, como me apetezca»).
   Rejilla fina de 8 columnas (filas de 40 px): cada widget se arrastra y se ensancha o alarga desde la esquina, de 2×2
   a 8×10, y los demás se apartan (lo que choca baja y todo sube lo que puede). Cada widget es un dato del catálogo
   (`series.py`: hábitos, cada hábito, pasos, sueño, peso, sesiones, km, gasto, gasto por categoría, cartera, tareas,
   próximos eventos), una gráfica (cifra, línea, barras, anillo, calor o lista, según el dato) y un periodo (hoy, 7
   días, 30 días, 1 año; al agrupar, cada dato suma, hace la media o coge el último según su `agg`).
   - Servidor: `GET /api/series/catalogo` y `GET /api/series?datos=a,b` (un valor por día del último año, `ahora`,
     `meta` y `partes` para los repartos). Lo de otras apps va en su propio try: si falla, ese dato sale vacío.
   - Web: `static/hub.html` (aparte de Hoy mientras se prueba; disposición en `localStorage`, «hubWidgets»).
   - Tom: `PantallaHub` tras Configurar → «Hoy nuevo». Cuando se apruebe, sustituye a `hoy.html` y a `PantallaHoy`.
2. El mundo compartido: `static/mundo.html`, GENERADA por `mundo/monta.py` con `mundo/plantilla.html`, el motor
   `mundo/bloque-vox.js` (con el zorro) y `mundo/escena-hoy.js` (la peña con el faro, el árbol y el zorro; luz y cielo
   según la hora real). La web la mete en un iframe (`hub.html`) y Tom en un `WKWebView` (`MundoVista.swift`, copia en
   `ios/Hoy/Mundo/`). Entra `window.mundo.estado({alegre, fallo, pausa, hora})` o `postMessage({mundoEstado})`; sale
   `{listo}` y `{toque}` (canal `mundo` en Tom, `postMessage({mundo})` al padre en la web). El ánimo sale de `habitos.dia`.
3. El archipiélago: `static/archipielago.html`, GENERADA por `mundo/monta-archi.py` desde `mundo/archipielago-base.html`
   (la maqueta aprobada, ya con Tierra rica y aligerada): sin lo de maqueta, a pantalla completa y con la hora real.
   Tocar el escenario del hub la abre encima (web: capa con iframe en `hub.html`; Tom: `ArchipielagoVista.swift`, copia
   en `ios/Hoy/Mundo/`). Tocar una isla la acerca y enseña su tarjeta; tocar la tarjeta o la isla otra vez manda
   `{abrir: ruta}` y se abre su sección. Las islas aún llevan valores de ejemplo (sus datos de verdad, en la fase 4).
4. Las islas, una a una, con datos reales.
5. Remate: el zorro sustituye a la mascota, foto para el widget, copia de Aitana.
