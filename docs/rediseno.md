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
1. El hub: en la web, `static/hub.html` (página aparte mientras se prueba: cabecera, cielo según la hora y la
   rejilla de widgets con «Editar», disposición en `localStorage`); en Tom, `PantallaHub` tras Configurar → «Hoy nuevo».
   Cuando se apruebe, sustituye a `hoy.html` y a `PantallaHoy`.
2. El mundo compartido (`mundo.html`, vista «hoy», puente de datos).
3. El archipiélago.
4. Las islas, una a una, con datos reales.
5. Remate: el zorro sustituye a la mascota, foto para el widget, copia de Aitana.
