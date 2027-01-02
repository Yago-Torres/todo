# Tom para iPhone, gratis con SideStore

«Tom» (antes «Hoy») es todo.yagotg.dev hecho app nativa (SwiftUI, sin web dentro salvo invest, que se abre tal cual: la web sigue para el ordenador, con los mismos datos). Añade lo que la web no puede: sueño, pasos, peso y entrenos que se mandan solos desde Salud, widgets, avisos locales, Siri y un modo voz para hablar con Tom como con el bot de Telegram.

Por dentro sigue llamándose `Hoy` (bundle `dev.yagotg.hoy`, targets y app group): cambiarlo gastaría App IDs nuevos en SideStore. Solo cambia el nombre que se ve.

Se instala sin Mac, sin cuenta de desarrollador de pago y con un PC Windows. Lo único que necesitas del PC es el primer día.

## Qué es y por qué así

Apple firma las apps gratis durante **7 días**. Pasado ese tiempo, la app deja de abrir. SideStore la renueva sola desde el propio iPhone, con LocalDevVPN conectado.

Los límites de la cuenta gratis:

- **3 apps activas** como máximo, contando SideStore. Tom cuenta como una app (el widget y «Leer luego» van dentro).
- **10 App IDs por semana**. Tom usa 3: la app (`dev.yagotg.hoy`), el widget (`dev.yagotg.hoy.widget`) y la extensión de compartir «Leer luego» (`dev.yagotg.hoy.compartir`). Al actualizar a la versión que trae «Leer luego», SideStore registra el ID nuevo: gasta uno de los 10 de esa semana.
- **Sin notificaciones push nativas.** Los avisos son locales: los programa la app en el propio iPhone.
- **Sin iCloud ni dominios asociados.** No hacen falta.

Fuentes: [FAQ de SideStore](https://docs.sidestore.io/docs/faq).

## Instalar SideStore (una vez, con el PC)

Esto se hace una vez. Lo necesitas otra vez solo si reseteas o actualizas el iPhone (ver [Primera vez](#primera-vez)).

**Requisitos del PC:** Windows 8 o superior, 64 bits. No sirve Windows 10 en ARM ni 32 bits. Conexión Wi-Fi (no datos móviles). Fuente: [requisitos](https://docs.sidestore.io/docs/installation/prerequisites).

1. Instala **iTunes** desde [la web de Apple](https://www.apple.com/itunes/) (recomendado) o desde Microsoft Store. Si no funciona, prueba la app Apple Devices.
2. Descarga **iloader** desde [github.com/nab138/iloader](https://github.com/nab138/iloader/releases), el instalador **MSI** (recomendado). Ejecútalo.
3. Conecta el iPhone al PC con el cable USB.
4. Abre iloader e inicia sesión con tu Apple ID. Es sensible a mayúsculas.
5. Elige tu iPhone y pulsa **Install SideStore (Stable)**.
6. En el iPhone, ve a **Ajustes > General > VPN y gestión de dispositivos**, en «App para desarrolladores» toca tu Apple ID y pulsa **Confiar**. En iOS 16 o superior, activa también **Modo de desarrollador** en Privacidad y seguridad; el iPhone se reinicia.

Fuentes: [instalación con iloader](https://docs.sidestore.io/docs/installation/install), [README de iloader](https://github.com/nab138/iloader).

## Instalar Tom

Haz todo esto en el iPhone.

1. Abre Safari y entra en `https://github.com/Yago-Torres/todo/releases/download/ios/Tom.ipa`. Se descarga el archivo. (Unas semanas seguirá también `Hoy.ipa`, el mismo archivo con el nombre de antes.)
2. Abre **SideStore** y ve a **Mis apps** (My Apps).
3. Pulsa **+** y elige el archivo `Tom.ipa` de la app Archivos.
4. Espera a que termine la instalación. Si se queda parada, cierra SideStore, vuelve a abrirla y repite.

> Nota: el paso del **+** viene de guías de terceros. La documentación oficial no lo detalla, así que si la pantalla es distinta en tu versión, busca el botón de añadir y el IPA en su lugar.

Fuente: [FAQ de SideStore](https://docs.sidestore.io/docs/faq).

## Primera vez

Abre **Tom** y pega estas tres claves. Son las mismas que usa el atajo del iPhone.

| Campo | Qué pegas |
|---|---|
| CF-Access-Client-Id | El `Client ID` de Cloudflare Access |
| CF-Access-Client-Secret | El `Client Secret` de Cloudflare Access |
| Contraseña | La contraseña de todo (`TODO_PASS`) |

Sácalas desde el PC:

```
ssh pi@192.168.1.70 'sudo cat /etc/cloudflare-access/todo-bot.json'
```

Después, en la pantalla de **Configuración** (la primera vez sale sola; luego, en **Ajustes › Ajustes de la app**, manteniendo pulsado el icono → **Ajustes de Tom** o con el enlace `hoy://configurar`), activa:

- **Salud**, para que la app lea sueño, pasos, peso y entrenos.
- **Avisos**, para los recordatorios locales. Una tarea con **Notificar** (la campana al apuntarla o en su ficha) avisa cada hora, de 9:00 a 22:00, el día que toca, hasta que la taches.
  Cada día hay dos avisos con lista (09/12, `ListaAvisos.swift`): **la mañana** a las 7:30 (el tiempo, los hábitos del día,
  lo primero de la agenda y las tareas que vencen) y **el cierre del día** a la hora de la última llamada de rachas (21:30
  por defecto: lo que falta y «¿Qué ha sido lo mejor de hoy?»). Mantén pulsado el aviso: cada hábito es un botón «✓» que
  lo marca sin abrir Tom, y el aviso vuelve sin sonido con los que quedan (iOS garantiza cuatro botones; el cierre usa
  uno para escribir lo mejor del día, que va a tu diario del vault). Sustituyen a la rutina de las 6:45 y al repaso de
  las 22:00, y en la Pi se apagaron los de Telegram. El domingo a las 19:00, «Tu semana, revisada» abre en Obsidian la
  revisión que escribe Claude (`obsidian://open?file=Diario/Semanas/<año>-S<nn>`).
  **Desde el 01/01/2027, solo lo principal** (Telegram, callado del todo): la mañana, el cierre (con la racha en juego), las
  tareas con hora, antes de entrenar, el domingo y el día de cobro (10:30, a Inversiones). Además, lo que provocas tú
  («Notificar», el Ladrillo al quitarlo, la voz, la escalada, los errores sin red). Fuera: la racha de media
  tarde, el «Para hoy» de las 9:00, el plan de ahorro, la review de inversiones, los cargos recurrentes y el Ladrillo cada rato.
- **Face ID**, si quieres que pida huella o cara al abrir.

## Qué sustituye

| Antes | Ahora |
|---|---|
| Atajos de Salud y de entreno que mandaban datos a la web | La app manda sueño, pasos, peso y entrenos sola. **Desactiva esas automatizaciones** para no duplicar registros. |
| Widget de Scriptable | Widget nativo de Tom. Añádelo desde la pantalla de inicio. |
| Icono web (PWA) en la pantalla de inicio | Puedes borrarlo. Telegram sigue avisando igual. |
| Scriptable en la pantalla de bloqueo | Widget **Un dato**: al añadirlo eliges pasos, sueño, hábitos, pendientes, gastos (lo que queda del ciclo), entreno, carrera o peso. Sirve en la pantalla de bloqueo y en StandBy (el pequeño). |
| Atajo de apuntar gastos | «Oye Siri, apunta un gasto en Tom» (o la acción **Apuntar un gasto** en Atajos, con nota y categoría). Contesta lo mismo que la notificación del atajo. El atajo de Apple Pay sigue igual. |
| Mandar un enlace al bot para leer luego | Compartir > **Leer luego** desde Safari. El bot lo resume igual y te lo manda por Telegram. |
| Importar en invest a mano lo de Trade Republic | En Trade Republic, Perfil › Extractos › **Exportar transacciones** (CSV) y Compartir > **Leer luego**: entra en tu cartera real de invest sin repetir lo que ya estaba (`POST /api/inversiones/csv`). Si el banco ve en TR un cargo con pinta de compra que invest no tiene, te avisa. |

El atajo manual de entreno de la web sigue sirviendo. No hace falta tocarlo.

## Siri, toque posterior y centro de control

El iPhone 15 (sin Apple Intelligence) no entiende frases libres: Siri solo reconoce las frases que declara la app, y siempre con «Tom» dentro. Hay dos tipos.

**Frases rápidas** (no pasan por Claude, contestan en un segundo):

| Dices | Hace |
|---|---|
| «Mueve el entreno a mañana en Tom» (o «al sábado», «a pasado mañana»…) | El entreno de hoy que falta por hacer pasa a ese día con su sesión. Si ese día ya hay gimnasio, se cambian las dos sesiones. |
| «Qué toca hoy en Tom», «Qué me toca mañana en Tom», «Qué toca el jueves en Tom» | Entreno, hábitos que faltan (si es hoy) y lo que vence. |
| «Marca creatina en Tom», «He hecho Core en Tom», «Marca un hábito en Tom» | Marca el hábito de hoy. |
| «Apunta una tarea en Tom» | Pregunta cuál y la apunta en Pendientes. |
| «Apunta un gasto en Tom» | Pregunta cuánto y lo apunta en el ciclo de Gastos. |
| «Cuánto me queda en Tom», «Cómo voy de dinero en Tom» | Lo que queda de presupuesto y a cuánto sale al día. |
| «Apunta el peso en Tom» | Pregunta cuánto pesas y lo apunta hoy. |
| «Abre pendientes en Tom», «Empieza el entreno en Tom» | Abre la app en esa sección (el entreno, en su página). |

**Dile a Tom** (texto libre, con Claude, como un mensaje al bot de Telegram): «Dile a Tom», «Pregunta a Tom» o «Pregúntale a Tom». Siri pregunta «¿Qué le digo a Tom?» y le dices lo que quieras: «mueve el de pierna al sábado», «recuérdame llamar al dentista el jueves a las 10», «he gastado 12 en la cena», «¿cuánto llevo de proteína?». Tarda unos 10 segundos. Lo que reorganiza la semana te lo propone y pregunta «¿Lo aplico?»: contesta «vale» o «no». Tom se acuerda de lo último que le has dicho durante 10 minutos, así que después puedes decir «y el de pierna al sábado».

**Habla con Tom** (modo voz): «Habla con Tom» abre la app en una pantalla que escucha, contesta en voz alta y vuelve a escuchar, como una llamada. Para con el botón **Parar** o quedándote callado unos segundos. Si sales (la X, otra sección u otra app) a media frase o mientras Tom piensa, no se pierde: lo dicho se manda igual y la respuesta llega como aviso del iPhone (o por Telegram si iOS ya cortó la conexión). Solo **Parar** descarta la frase a medias. La primera vez pide permiso para el micrófono y el reconocimiento de voz.

Si una frase no la pilla, mira en la app **Atajos > Tom**: ahí salen todas, y desde ahí se pueden lanzar o añadir a la pantalla de inicio.

### Toque posterior (dos toques en la espalda del iPhone)

1. Abre **Atajos**, pulsa **+** para crear un atajo y añade la acción **Habla con Tom** (búscala por «Tom»). Si prefieres que Siri te pregunte en vez del modo voz, usa **Decirle algo a Tom**.
2. Ponle de nombre «Tom» y guárdalo.
3. Ve a **Ajustes > Accesibilidad > Tocar > Toque posterior**, elige **Doble toque** (o Triple toque) y, en la sección Atajos, elige el atajo **Tom**.

Desde entonces, dos toques en la espalda del iPhone abren Tom escuchando.

### Centro de control y botón de acción (iOS 18)

Abre el centro de control, mantén pulsado un hueco, toca **Añadir un control** y busca **Tom**: el control **Habla con Tom** abre el modo voz; **Apuntar nota** abre la caja de apuntar (ver «Notas rápidas y apuntar»). El mismo control se puede poner en la pantalla de bloqueo (en lugar de la linterna o la cámara). El iPhone 15 no Pro no tiene botón de acción; en un modelo con botón, también se puede asignar ahí.

## Actualizar

Cada cambio en `ios/` compila una nueva versión en GitHub Actions. Para actualizar:

1. Descarga el IPA nuevo como en [Instalar Tom](#instalar-tom).
2. Instálalo encima en SideStore. Tus datos se conservan.

Si ya tienes Hoy o Tom en SideStore, la instalación del IPA nuevo la reemplaza. No hace falta borrarla antes.

## Cómo se compila

- **XcodeGen** genera el proyecto desde `ios/project.yml`. No hay `.xcodeproj` en el repo.
- **GitHub Actions** (`.github/workflows/ios.yml`) compila en una máquina `macos-15` con Xcode 16. No firma el código.
- **ldid** mete los permisos (entitlements) dentro del `.app`, del widget y de la extensión de compartir. SideStore los lee de ahí al firmar.
- El resultado es `Tom.ipa` (y una copia `Hoy.ipa` para el enlace viejo), publicado en la release `ios`.

Si la compilación falla, el registro de errores queda descargable sin iniciar sesión: https://github.com/Yago-Torres/todo/releases/download/ios-log/errores.txt

## Si algo falla

| Síntoma | Qué hacer |
|---|---|
| Tom deja de abrir (la app caducó) | Abre **LocalDevVPN** y pulsa **Connect**. Abre SideStore, ve a **Mis apps** y toca el contador **7 DAYS**. Necesitas Wi-Fi. |
| SideStore no refresca o da error de conexión | Usa LocalDevVPN, no StosVPN ni WireGuard. Reinicia LocalDevVPN y SideStore. Si sigue, vuelve a sacar el archivo de emparejamiento con iloader. |
| «App ID limit» o demasiados App IDs | Apple da 10 IDs por semana y cada instalación de Tom necesita 3 (app, widget y «Leer luego»). Espera a la semana siguiente y vuelve a instalar. No hay atajo. |
| Pide código 2FA y no entra | Comprueba que el código es el último que llegó. En iOS 18.1 o superior: apaga Wi-Fi y datos, ve a **Ajustes > tu nombre > Inicio de sesión y seguridad > Obtener código de verificación** y escribe el código en SideStore. Si sigue, cambia el servidor Anisette en los ajustes de SideStore. |
| SideStore se queda colgada al instalar o actualizar | Ve al escritorio del iPhone para que termine. Cambia el servidor Anisette y reinicia el iPhone. |
| Salud no tiene datos | Ajustes > Salud > Acceso a datos > Tom: activa las categorías. Luego abre Tom y espera unos segundos. |
| Tom no sale al añadir widgets | Abre Tom una vez después de instalar (iOS registra los widgets al abrirla) y, si sigue sin salir, reinicia el iPhone. Si al instalar SideStore preguntó por las extensiones (o el límite de App IDs), elige **conservarlas**: sin `dev.yagotg.hoy.widget` el IPA se instala sin widget. En SideStore → Mis apps → Tom → App IDs deben verse los tres. |
| Widget vacío | Abre Tom una vez con Wi-Fi y espera a que cargue. Luego vuelve a la pantalla de inicio. |
| El widget «Un dato» enseña otra cosa | Mantenlo pulsado, **Editar widget** y elige el dato. En la pantalla de bloqueo: mantén pulsado el fondo, **Personalizar** y toca el widget. |
| Siri dice que no encuentra la app o no entiende la frase | Abre Tom una vez después de instalar o actualizar: es cuando iOS registra las frases. Di siempre «en Tom» al final (o «Dile a Tom» al principio). Los hábitos para «Marca … en Tom» se actualizan cada vez que abres la app. |
| «Dile a Tom» dice que Tom no responde | El bot de Telegram (todo-bot) está parado en la Pi: `sudo systemctl restart todo-bot`. Las frases rápidas siguen funcionando sin él. |
| El modo voz no escucha | Ajustes > Tom: activa Micrófono y Reconocimiento de voz. |
| «Leer luego» no sale al compartir | En la hoja de compartir, desliza la fila de apps hasta **Más** y activa **Leer luego** (puedes subirlo arriba). |
| «Leer luego» dice que faltan las claves | Abre Tom una vez: las claves se guardan en el contenedor compartido y la extensión las lee de ahí. Si sigue, reinstala el IPA con SideStore para que renueve el app group de las tres partes. |
| Lo guardado sale «Sin resumir todavía» | La nota se guarda al momento y el bot la resume en un minuto o dos (te llega por Telegram). Si no llega, el bot está parado: la nota se queda con el enlace. |
| Tras actualizar o resetear el iPhone, nada funciona | El archivo de emparejamiento caduca. Repite la sección [Instalar SideStore](#instalar-sidestore-una-vez-con-el-pc) con iloader. Tus datos siguen en el servidor. |

Si nada de esto funciona, mira el [registro de errores](#cómo-se-compila) o el servidor de Discord de iloader, que es donde atienden los problemas de iloader.

## Pantallas nativas y tema

Todas las secciones son SwiftUI (`Hoy/Nativo/`, una línea cada una en `Registro.swift`), con la barra de abajo también
nativa (`Dock.swift`, la gota lima que se desliza con muelle). Ya no hay WKWebView: cualquier ruta que llegue (widgets,
controles, avisos, accesos del icono, Siri, `hoy://ruta?r=…`) abre su pantalla nativa con `Navegador.abre`, y una ruta
desconocida abre Hoy. `/carrera.html` abre la pantalla de Carrera con Entreno marcado en la barra; `?hecho=id` marca el
hábito y `/pendientes.html?nueva=1` enfoca el campo de apuntar.

**Arranque instantáneo** (`Hoy/Arranque.swift`): cada modelo pinta al crearse su copia de Local, sin esperar a la red ni a
Face ID (el bloqueo tapa, pero debajo ya está pintado). El tema sale de una instantánea guardada (`TemaGuardado`, sin
decodificar el catálogo de 60 KB hasta después del primer fotograma), las letras se registran al usarlas (`Letras.swift`,
ya no en `UIAppFonts`), y la sesión de audio, las Live Activities, las subidas, CoreMotion (1,5 s), los atajos, Salud y
los avisos van detrás. Después, `Precarga` crea los modelos de las demás secciones de la barra, uno a uno: al cambiar de
pestaña no hay «Cargando…». Lo que llega de la red sustituye a la copia con el muelle de pantalla.

**Modo noche** (`Compartido/Noche.swift`, `Hoy/ModoNoche.swift`; Configurar → Apariencia → Modo noche): por horas (23:00 a
7:00 por defecto) o de la puesta a la salida del sol (calculadas con la hora de Madrid o de Canarias, sin ubicación).
Fuerza oscuro y pasa cada token del tema por un filtro cálido (menos brillo, menos azul, el acento más apagado). Entra y
sale con un fundido de un segundo (`TransicionFundido`). El widget y las Live Activities lo aplican al leer
`ColoresGuardados` (la próxima vez que iOS los repinte).

- `Datos.swift`: lee `/api/hoy` y `/api/state` (sin red, la copia de Local) y marca al momento; sin red, a la cola.
- `PantallaHoy.swift`: anillos del día, hábitos de hoy, entreno, «Para hoy», salud, carrera y gastos.
- `PantallaHabitos.swift`: la semana de cada hábito; tocar un día lo marca (desliza para ver semanas anteriores).
  Desde el 25/11, en mosaico como el widget de la semana (Yago lo eligió entre mosaico, collar y banda): casillas
  redondeadas; lo hecho relleno, lo que no tocaba con la racha viva o ya cuenta como hecho (al día, cubierto hasta…)
  en oscurito, lo que la rompió con borde ámbar, los días libres rayados y hoy con borde del color.
  «Editar» (`Habitos/EditorHabitos.swift`, `GestorHabitos.swift`): crear, cambiar (nombre, color, días por semana, cada
  cuántas semanas), ordenar, borrar y planificar la semana. Cada cambio es una operación de la cola (ver «Sin red» abajo):
  funciona igual sin conexión. Para campos nuevos de un hábito: `GestorHabitos.edita(id, cambios: [...])` / `crea(campos:)`.
- `Ajustes/`: `/ajustes.html` nativo (`PantallaAjustes`) y las mismas secciones dentro de Configurar
  (`SeccionAjustesTom`): nombre, sonidos, secciones (módulos activo/en la barra), límites del móvil y mascota
  (`EditorMascota`). `ModeloAjustes` lee y guarda `/api/ajustes` (sin apariencia ni disposición: el servidor las
  conserva; sin red, a la cola). La vista previa de la mascota es `HuecoVistaMascota`: cambiar su cuerpo por la mascota
  nativa cuando exista.
- `PantallaEditable.swift`: ver «Pantallas editables» abajo.
- `FondoCalma.swift`: el plasma de caracteres de calma.js en Canvas (15 fps, quieto con «reducir movimiento»), con la
  intensidad del fondo elegido en Configurar → Apariencia.

**El tema está en un solo sitio: `Hoy/Tema.swift`.** Paleta «Hormigón» (grises) + acento «Salvia», letra Instrument
Sans (variable, `Hoy/InstrumentSans.ttf`, registrada al usarla), esquinas suaves (12/8/pastilla). Colores claro/oscuro, radios,
espacios, muelles y letra. Las vistas nativas solo usan `Tema.*`. Para cambiar la letra: empaqueta el `.ttf` en
`Hoy/`, añade su línea en `Letras.swift` (familia → ficheros) y pon su nombre de familia en `Fuentes` (`texto`, `titulo`,
`cifras`); sin familia, SF Pro (`diseno` elige `.rounded`, `.serif`…). Otro tema = otra `Paleta`/`Fuentes` en
`Tema.actual`.

### Pantallas editables (orden y ocultos de los bloques)

Cada pantalla nativa puede dejar que se ordenen y escondan sus bloques con `PantallaEditable`
(`Hoy/Nativo/PantallaEditable.swift`). Pinta la cabecera, los bloques en el orden guardado, el modo «Editar» en la
propia pantalla y el menú de mantener pulsado un bloque. Se guarda en la disposición `app-<seccion>` (la misma clave que
la barra de abajo: `app-hoy`, `app-entreno`…), que el servidor ya guarda y sincroniza.

```swift
PantallaEditable(pantalla: "app-entreno", titulo: "Entreno",
                 bloques: Self.bloques,                  // [("plan", "Plan de hoy"), ("series", "Series")]
                 recarga: { await datos.recarga() }) { editar in
    Cabecera(editar: editar)                              // `editar` abre el modo edición (botón propio)
} bloque: { id in
    switch id {
    case "plan": Plan()
    case "series": Series()
    default: EmptyView()
    }
}
```

- **Los ids de bloque son estables**: lo que se guarda en el servidor es el id, no el nombre ni la posición. No los
  cambies nunca; un bloque nuevo se añade al final de la lista sin tocar los demás. Un bloque que decide no pintar nada
  (sin datos) devuelve `EmptyView()`.
- Para que Configurar → Pantallas la muestre editable, añade su línea en `PantallasEditables.bloques`
  (`clave: bloques`). Las pantallas del registro que no estén ahí salen allí desactivadas, con «pronto».
- `pie:` (opcional) pinta algo tras el último bloque, `recarga:` activa tirar para recargar, y
  `@Environment(\.editarPantalla)` permite abrir la edición desde dentro de un bloque.

### Entreno y Carrera nativos (`Hoy/Nativo/Entreno/`, `Hoy/Nativo/Carrera/`)

- **Datos**: `DatosEntreno` lee `/api/state` y guarda con un PUT del estado entero con `X-Version`, como la web. Un 409 se
  junta con `Fusion` a partir de lo último del servidor; sin red, el PUT va a la cola de `Local` (con su base) y la copia
  local se queda con lo cambiado. Solo reescribe `rutinas`, `log`, `plan`, `sesion`, `gym` y `peso`; lo demás va tal cual.
- **Modo entreno** (`SesionEnCurso`, `VistaSesion`): serie a serie en `gym` de hoy, marcar manteniendo 0,6 s, descanso
  a pantalla completa (−15/+15/Terminar, pitidos y vibración), récords y doble progresión como entreno.html. La pantalla no
  se apaga. Lo que está en marcha (y una copia de la sesión) va en `UserDefaults` «entreno.enMarcha»: si iOS mata la app,
  `Entreno.init` vuelve a Entreno y la sesión se reabre. La rutina guiada (`GuiaEnCurso`) igual, «entreno.guiaEnMarcha».
- **Isla**: la sesión nativa alimenta la Live Activity (`Entreno.muestraNativo`) y el «Serie hecha» de la isla la marca
  la propia pantalla nativa (`Entreno.nativo`), también en segundo plano.
- **Monigotes y cuerpo**: `monigotes.json` y `cuerpo.json` salen de `static/monigotes.js` y del `CUERPO` de
  entreno.html (un script de node que los evalúa). Si cambian en la web, hay que regenerarlos.
- `/carrera.html` abre su pantalla (`PantallaCarrera`) con Entreno marcado en la barra; desde Entreno, la tarjeta de
  Carrera la abre en hoja.
- **Carreras del COROS** (`Actividades.swift`): la carta «Tus carreras», «Subir .fit» y el detalle (`PantallaActividad`:
  cifras, mapa de MapKit, ritmo y pulso, km a km). Info.plist declara el tipo `com.garmin.fit`, así Tom sale en Compartir
  de la app del COROS; el fichero llega por `onOpenURL` (HoyApp) y `CarrerasFit.sube` lo manda a `/api/actividad/fit`.
  Si en Compartir se elige la extensión («Leer luego», que también sale como Tom), `FitCompartido` la manda igual
  (`API.mandaFit`, 31/12): antes decía «No encuentro ningún enlace que guardar».
- **La Pi** (`Sistema/PantallaSistema.swift`): la tarjeta «La Pi» en Hoy (`BloqueSistemaHoy`, GET /api/sistema) abre `/sistema.html`
  nativa (Resumen, Fallos, Consumo con gráficas) con «‹ Hoy». **Carrera** desde Entreno: `AccesoCarrera` arriba del todo, y
  «‹ Entreno» en `PantallaCarrera`.
- **Guiadas a medias** (`GuiaEnCurso.sal`, `HoyYSemana`: `BotonGuia`, `EstadoGuia`): salir apunta lo hecho con `POST /api/guia`;
  la tarjeta enseña el %, «Seguir desde el paso N» y el ajuste del lunes. `RutinaGym` conserva `adapta` y `ajuste`.
- **Rutas** (`Rutas.swift`): en el detalle, «Contra tu fantasma» (la última vez en esa ruta), los segmentos por los que
  pasó y «GPX para el reloj» (`API.gpx` lo baja a un temporal y `HojaCompartir` lo pasa a la app del COROS). En Carrera,
  `CartaRutas`: la biblioteca con las sugeridas para la próxima carrera del plan y tus segmentos. Renombrar rutas y crear
  segmentos, en la web.

## Sin red: la cola de operaciones

Todo lo de Tom funciona sin conexión y se sincroniza solo al volver (`Compartido/Operaciones.swift`, `Hoy/Sincro.swift`).

- **Operaciones con intención**, no copias del estado: `{op: "habito.edita", id, cambios}`, `habito.crea/borra/ordena`,
  `plan.pon`, `gasto.edita/borra/restaura`, `presupuesto.pon`, `regla.pon/borra/ordena/rechaza/aplica` y `recurrente.marca`
  (Gastos, `Compartido/OperacionesGastos.swift`), y también `viaje.pon/borra/asigna`, `ajustes.pon` (ingreso, día de
  cobro, hucha) e `ingreso.edita/borra/restaura`. Van a la cola de Local (método `OP`, ruta = el estado que
  tocan) junto a las peticiones de siempre (marcas, tareas, gastos, documentos), en un único orden.
- **Al apuntarlas** se pintan ya: la copia que se ve es «lo último del servidor (`BASE GET …`) + lo pendiente encima», y se
  rehace al bajar datos frescos, al mandar o al descartar. Sigue ahí aunque se cierre la app.
- **Al salir**: GET del estado fresco → operación encima → PUT (con `X-Version` en `/api/state`); en un 409, otra vuelta.
  Nunca pisa lo que hizo el bot o la web. Un 400/404/422 es un rechazo: se avisa con su texto y queda para descartarlo.
  Otros fallos, reintento con espera creciente (y la app vuelve a probar sola a esa hora).
- **Ids provisionales**: una tarea o un documento creados sin red llevan `tmp:…` (cabecera `x-tom-tmp`); al llegar se
  apunta el id real (`Local.alias`, también las tareas que cambian de id al editarlas) y lo de detrás sale con el bueno.
  Los documentos subidos sin red se abren desde la copia del iPhone.
- **Cuándo sale**: al volver la red (`Red`), al volver a primer plano, en la tarea de fondo (`Avisos`) y en cuanto se
  apunta algo con red (`Hoy/Nativo/Cola/EstadoCola.swift`).
- **Indicador**: encima de la barra, «N cambios por enviar» (`IndicadorCola`); tocarlo abre la lista con reintentar y descartar.
- Prueba de la lógica pura: `Pruebas/PruebaOperaciones.swift` (fuera de los targets).

## Gastos: flujo, reglas y recurrentes (`Hoy/Nativo/Gastos/`)

- **Flujo** (`FlujoGastos.swift`, bloque `flujo`, el primero): de lo que entra (sueldo + extras) a cada categoría, la hucha
  y lo que queda, con bandas bezier (`BandaFlujo`) que se dibujan al cargar (quietas con «reducir movimiento»). Sin
  ingreso, o gastando más de lo que entra, sale de lo gastado. Las pequeñas van en «Otros». Tocar una banda la resalta y
  filtra los movimientos. Las etiquetas tienen un hueco mínimo que crece con Dynamic Type: no se pisan.
- **Reglas** (`ReglasGastos.swift`, bloque `reglas`): «si el concepto contiene "mercadona" → Súper». Las propone el
  servidor (`GET /reglas`) y Tom al corregir la categoría de un gasto (tarjeta «¿Siempre así?»); aceptar, editar, rechazar,
  ordenar, borrar y «aplicar a N anteriores» son operaciones de la cola: sin red también. Las aplica el servidor a lo que
  entra por `/gasto` (bot, banco, tickets, Apple Pay). Regla en `~/gastos/CLAUDE.md`.
- **Recurrentes** (bloque `suscripciones`, ahora «Recurrentes»): semana, mes o año, con el próximo cargo, total al mes y al
  año; confirmar o ignorar (`recurrente.marca`). El aviso del día antes (`AvisosRecurrentes.swift`) está apagado desde el
  01/01/2027 (solo los avisos principales): borra los que quedaran y Configurar ya no tiene su interruptor.
- **Viajes y hucha** (`ViajesGastos.swift`, `DatosGastosViajes.swift`): crear, cambiar y borrar viajes (nombre, fechas,
  presupuesto, moneda con el cambio de hoy del BCE por `/cambio`, compartido con la pareja). Al crear uno se lleva los
  gastos que ya eran suyos (la misma regla que `que_viaje()` del servidor, en `OpsGastos.queViaje`) y se pueden devolver
  al ciclo con «Deshacer». La hoja del viaje enseña el desglose, las cuentas con la pareja, «Saldar» (un gasto
  `reparto: pago|cobro`) y sus gastos. La hucha: lo que apartas cada ciclo, las sugerencias 3/4/6 y el plan ciclo a ciclo.
- **Ajustes del ciclo** (`AjustesGastos.swift`, en «Presupuestos»): cuánto cobras y el día de cobro (vuelve al ciclo de
  hoy). Sin red se guardan, pero las cuentas del ciclo (las calcula el servidor) no cambian hasta que llegan.
  Sin meta de inversión desde el 09/12: la fila «Inversión» y la banda del flujo son lo comprado de verdad en Trade
  Republic (`inversion.cuenta`, de invest); tocar su banda pone en el pie las compras del ciclo (`inversion.ops`), no
  filtra movimientos. En Hoy, `FilaHabito` pinta «N fallos» (`Habito.fallos`: las multas del mes).
- **Categorías propias** (19/11, en «Presupuestos»): el nombre se edita en la fila, la ✕ la quita (lo suyo pasa a Otros y
  sus reglas se van) y la fila de abajo crea una (antes de Otros). Operaciones `cat.pon` y `cat.borra` (Operaciones.swift).
- **Ingresos** (`IngresosGastos.swift`): editar y borrar (con deshacer). «Me devuelven» puede ir **contra un gasto** (09/12,
  `ContraGasto.swift`): al apuntar y en el editor, «Contra qué gasto» abre la lista de los gastos de alrededor (60 días antes,
  7 después; buscar mira todo el historial) y el ingreso lleva `contra` y la categoría del gasto. El editor del gasto enseña
  lo que te han devuelto y tu parte; la lista de movimientos, «tu parte X». Apuntar lleva día y, en un viaje en otra moneda,
  la moneda; tras apuntar sale «Deshacer» (una operación `gasto.borra`/`ingreso.borra`). El editor de un gasto de un viaje
  compartido elige el reparto.
- Todo por instancia: Yago y Aitana nunca se mezclan.

## Apariencia, gestos e isla

**Temas al estilo monkeytype + colores libres.** Catálogo v2 (`GET /apariencia.json`, copia en `Hoy/apariencia.json`):
`temas` (base, acento, letra, títulos, esquinas, fondo, modo, con su «vibra») y `sugerencias` de base y acento.
Lo elegido (`GET/POST /api/apariencia`): `{tema (id o "propio"), modo, base, acento (hex), fuente, titulos, esquinas,
fondo, aparato}`. Elegir un tema copia sus valores; tocar cualquiera después lo deja en «propio».
- **Aparato** (`aparato`: `calma` o `hardware`, que en Ajustes se llama «juno1980»): la carcasa, aparte de los colores.
  `Compartido/Juno.swift` tiene las piezas (panel atornillado, vúmetro de aguja ámbar, cifra en LCD, materiales fijos
  de `~/estilo/hardware.css`). Con `Tema.juno`, `.carta()` es un panel con tornillos, `EstiloHundir` baja la tecla en vez
  de encoger, las cifras van en Share Tech Mono y los anillos de Hoy son vúmetros. El widget lo lee de
  `AparatoGuardado` (app group): fondo atornillado y vúmetros en vez de anillos (los accesorios siguen con anillos).
  Letras LCD (`ShareTechMono-Regular.ttf`, `VT323-Regular.ttf`, OFL) solo en la app; el widget usa la mono del sistema.
- **Rediseño (hub con mundo de vóxeles, en curso desde el 13/12; plan en `docs/rediseno.md`):** las letras del hub
  (`BigShouldersDisplay.ttf` y `WorkSans.ttf`, variables, OFL) en `Letras.swift`, y `Hoy/Mundo/three.min.js` (three.js r128)
  para el mundo compartido con la web, que irá en un `WKWebView`. Comprobar en el iPhone que iOS registra la familia
  «Big Shoulders Display» (su instancia por defecto se llama «Thin»).
  Fase 1 (`Hoy/Nativo/Hub/`): `PantallaHub`, Hoy a tu manera. Rejilla fina de 8 columnas (filas de 40 pt) con los
  widgets que crea Yago: un dato de `/api/series/catalogo`, una gráfica (cifra, línea, barras, anillo, calor o lista) y un
  periodo (`HubDatos`, `HubWidgets`). Mantener pulsado entra en edición: mantener y arrastrar mueve, la esquina ensancha y
  alarga (`HubDatos.asienta`: lo que choca baja y todo sube), tocar abre el creador. Se guardan en `hubWidgets` (app group).
  Se enciende en Configurar → «Hoy nuevo»; `PortadaHoy` (Registro) elige entre ella y `PantallaHoy`.
  Escenario del hub (desde el 13/12): el archipiélago con el zorro en Hoy (`archipielago.html?modo=escenario`, gira
  solo; sin toques: tocarlo abre `ArchipielagoVista`). Antes, fase 2: el escenario era el mundo de vóxeles compartido con la web (`MundoVista.swift`: `Mundo.shared`, un `WKWebView`
  que carga `Hoy/Mundo/mundo.html` del paquete, sin red). `mundo.html` se genera en `~/todo/mundo/monta.py`: copiarla aquí
  al cambiarla. Tom le pasa el ánimo del zorro (`habitos.dia`) y la pausa; la página avisa con «listo» y «toque».
  Fase 3: tocar el escenario abre el archipiélago a pantalla completa (`ArchipielagoVista.swift`: un `WKWebView` con
  `Hoy/Mundo/archipielago.html`, generada en `~/todo/mundo/monta-archi.py`). Tocar una isla la acerca; tocarla otra vez
  o su tarjeta manda `{abrir: ruta}` y Tom cierra el archipiélago y abre esa sección.
  Fase 4: el archipiélago pide `/api/mundo` y cada isla enseña tus datos (`DatosMundo.swift`). El archipiélago sale
  solo en Hoy, como en la web: las franjas con la isla de cada sección arriba de Hábitos, Entreno, Salud, Gastos,
  Inversiones y Pendientes se quitaron el 31/12 (Yago: «el archipiélago solo en Hoy… el resto, pantallas llenas, como
  en la web»), y con ellas `IslaSeccion.swift` y las `Hoy/Mundo/isla-<id>.html`.
  Fase 5: widget «Tu mundo» (`HoyWidget/MundoWidget.swift`, kind `TomMundo`): la foto del escenario que hace
  `Mundo.foto()` al estar listo y al salir del hub, guardada en el app group (`Almacen.guardaFotoMundo`, `mundo.png`).
  **Desde el 13/12 el hub es la portada**: `hubPortada` (registrada a `true` en `Almacen.defaults`; Configurar →
  «Hoy nuevo» la apaga y vuelve `PantallaHoy`). El icono principal (`AppIcon`) es la cara del zorro, claro y oscuro;
  también como alternativo `Icono-zorro`, que `IconoTema.aplica` pone por encima del icono del tema (al abrir y al
  cambiar de tema) mientras el hub sea la portada.
- **Solarpunk, Plano y Conserje** (`solar`, `plano`, `conserje`; `Hoy/Aparatos.swift`): `Tema.solar/plano/conserje`.
  `.carta()` pasa a carta blanca redonda, pieza de plano con marcas de registro o marco doble granate y oro; los anillos
  de Hoy, a arcos de sol (`ArcoSol`), cotas (`CotaPlano`) o medallones (`MedallaConserje`). Plano y Conserje imponen
  sus colores (`PaletaAparato.aplica` en `Aspecto.construye`), como el `!important` de la web. Solarpunk pone la
  cabecera de Hoy sobre una foto (`PortadaSolar`, `Hoy/nube.webp` y `estanque.webp`, de Wikimedia, con su crédito).
  Iconos: `Icono-solar`, `Icono-plano`, `Icono-conserje`. El widget sigue igual con estos tres.
- **Oficina** (`oficina`, la carcasa de invest, 25/11; `Hoy/Oficina.swift`): `Tema.oficina`. Colores de invest (blanco y negro,
  `PaletaAparato`), Inter y cartas planas con borde fino (`EstiloCarta`), sin dibujo de fondo; la barra de abajo no
  cambia (la de siempre, con su gota). En Hoy, `FranjaOficina` tras la cabecera (cada hábito de hoy en su mesa: pendiente,
  teclea; `listo`, se va a casa; tu despacho a la derecha) y `BecariosOficina` al final (en la web van en la esquina).
  Pixel art en `Canvas` + `TimelineView` (`DibujoOficina`, `Pixeles`), luz por la altura real del sol (`LuzOficina`, la
  misma mezcla que `luz()` de `~/estilo/oficina.js`). Los becarios no guardan estado: sus rondas salen del reloj.
  Icono: `Icono-oficina` (el muñeco en su mesa). El widget sigue igual.
- `Compartido/Oklch.swift`: la fórmula de calma.js `genera()` cifra a cifra (OKLCH de Ottosson): base + acento →
  todos los tokens de claro y oscuro, la gota y el ascii. #F2F2F2 + #4E7A62 → oscuro fondo #131313, acento #87B098.
- `Hoy/Aspecto.swift` construye `Tema.actual` (@Observable: se repinta todo con un fundido), lo guarda en el app group,
  sincroniza al arrancar y al volver, y manda cada cambio (sin red, a la próxima sin pisarlo). Widget y Live
  Activities leen los colores resueltos (`ColoresGuardados`, en oscuro).
- Letras (variables o regular+bold, registradas al usarlas: `Letras.swift`): Instrument Sans, Inter, Manrope, Geist, IBM Plex Sans, DM Sans,
  Space Grotesk, JetBrains Mono, Fraunces, Shippori Mincho, Zen Kaku Gothic New; «sistema» = SF Pro. `titulos` es la
  letra de los títulos.
- Configurar → Apariencia (desde el 26/12, como la web): vista previa, Aparato (Oficina, Tierra, juno1980, Solarpunk,
  Plano, Conserje; otro solo si es el que ya tienes), Color (Verde, Azul, Teja, Violeta, Tinta: acento + fondo),
  Modo, Icono a juego y el modo noche. Se quitaron la rejilla de temas y «Personalizar» (fondo y acento libres, letra,
  títulos, esquinas, fondo de caracteres, Restablecer) y, en los ajustes, Sonidos; lo ya elegido no cambia.
- Configurar → Pantallas: orden y ocultos de la barra (`app-dock`) y de todas las pantallas nativas del registro (`app-hoy`…;
  las que aún no usan `PantallaEditable` salen con «pronto»); en Hoy también el botón de editar o mantener pulsado un bloque.

**Gestos.** Deslizar a los lados cambia a la sección siguiente/anterior según el orden de la barra (con paso de página;
en Pendientes, Docs y Gastos, solo desde los bordes, porque sus filas se deslizan). En la barra, arrastrar el dedo mueve
la gota con él (vibra al pasar por cada sección) y al soltar va a la de debajo; tocar sigue igual.

**Modo voz desde la app**: el botón de micro en la cabecera de Hoy, mantener pulsada la barra de abajo o `hoy://voz`. El micro crea un `AVAudioEngine` nuevo en cada escucha, después de activar la sesión
`.playAndRecord` (si no, el inputNode nace sin entrada: 0 Hz); si aun así no hay entrada, reintenta a los 0,3 s y el
error dice Hz, canales y categoría de la sesión.

**Isla dinámica** (`Hoy/Isla.swift`, `Compartido/AvisoActividad.swift`, `HoyWidget/AvisoLiveActivity.swift`), además
del entreno serie a serie. Las cuentas atrás son `Text(timerInterval:)`: no despiertan la app; caducan solas y se
terminan al acabar o al volver a la app.
- Descanso: va en la actividad del entreno serie a serie.
- Escalada: comprimiendo / subiendo % y «listo» (o el error) al acabar.
- «Día en la isla» (Configurar, apagado por defecto): anillos de hábitos, pasos y sueño hasta las 22:00.

## Decoración por tema, sonidos y mascota

- **Fondo de cada tema** (`Hoy/Nativo/Decoracion/FondoTema.swift`, detrás de todas las pantallas nativas desde
  Pestanas): la clave `decoracion` de cada tema del catálogo (~/estilo/herramientas/catalogo.py; la web la ignora).
  Washi con olas (Shibuya), kintsugi (Kioto), pétalos (Sakura), barrido (Terminal), papel (Prensa), rejilla neón (Miami),
  formas (Bauhaus), curvas de nivel (Bosque, Fiordo), manchas (Matcha, Lavanda, Arena, Café), estrellas (Medianoche),
  rejilla fina (Braun) y el ASCII de siempre (Hormigón, Calma, Grafito). Canvas a 8–24 fps; los quietos solo se
  repintan mientras se mueve el dedo o el iPhone (`Movimiento.swift`: CoreMotion a 15 Hz y un reconocedor que solo mira).
  Respeta la intensidad del fondo y «reducir movimiento». Un tema «propio» usa la decoración del tema con su misma base.
- **Cambio de tema con círculo** (`CambioTema.swift`): foto de la pantalla encima y un agujero que crece desde el toque.
- **Icono a juego** (`Assets.xcassets/Icono-<tema>.appiconset`, `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` en
  project.yml): al cambiar de tema, `setAlternateIconName` (interruptor en Configurar → Apariencia; iOS avisa siempre).
  Se generan en la Pi con PIL (fondo = acento, visto = base): ver el commit que los añade.
- **Sonidos** (`Sonidos.swift`): sintetizados con AVAudioEngine (madera, bambú, 8bit, campanas, clic, sintetizador; clave
  `sonido` del catálogo). Suenan con cada `Haptica.shared.toca` si «sonidos» está encendido en Ajustes. Sesión `.ambient`.
- **Mascota** (`Hoy/Nativo/Mascota/`): mascota.js portado a Canvas (mismo azar: misma forma que en la web).
  `MascotaVista(ajustes:estado:presencia:reaccion:pasea:)` es reutilizable (vista previa de Ajustes); `MascotaHoy` la pone
  en la cabecera de Hoy con el estado de los datos y se alegra al marcar.
- **Completar el día** (`CelebracionDia`): confeti con los colores del tema, háptica «día» y su sonido.

## Tiempo de uso (antes «Uso de apps» y «Freno»)

Tom no puede leer el Tiempo de uso (Apple solo lo deja con cuenta de pago). Hasta el 16/12 había un freno con Atajos
(espera, «Entrar», pases) y hasta el 02/01/2027 Tom medía cada app con dos automatizaciones («Abrir app» y «App
cerrada»). Ninguno de los dos funcionaba bien y Yago no quiere que Tom mida («no está funcionando, ni quiero que lo haga»). Ahora:

- **El bloqueo, iOS**: Ajustes → Tiempo de uso → **Límites de apps** (y **Tiempo de inactividad** de noche).
- **La medida, una captura a la semana** (`Hoy/TiempoDeUso.swift`): el domingo, una captura de Ajustes → Tiempo de uso →
  Ver toda la actividad (vista Semana), compartida con Tom. O un atajo: «Obtener las últimas capturas de pantalla» →
  **Mandar tiempo de uso**, la acción nueva, que la manda a `/api/foto` con la pista «tiempo de uso». El bot la lee con
  Claude y la Pi la guarda por semana (`POST /api/pantalla/semana`). **Salud → Móvil** (`MovilSalud.swift`) enseña la
  media frente al objetivo del plan (4 h hasta marzo, 3 h desde abril), los días por encima (aproximados, salen de las
  barras), las semanas dentro del objetivo y las apps que más usaste. Lo explica Ajustes → **Tiempo de uso** (`SeccionTiempoDeUso`).
- «Abrir app» solo sirve ya para el **Ladrillo**: con él puesto devuelve `hoy://freno?app=X`, y sin él no hace nada.
  «App cerrada» no hace nada; sigue ahí para que las automatizaciones viejas no den error. Ya no hay «¿sigues?» ni
  `POST /api/pantalla/dias`, y Ajustes ya no enseña los límites por app (siguen guardados en el servidor).

## Ladrillo (modo «brick phone» con NFC)

Una pegatina NFC hace de Brick. En **Atajos → Automatización → + → NFC**, escanea la pegatina y marca **Ejecutar inmediatamente**; añade la acción **Ladrillo** de Tom (Alternar) y un **Si** con su resultado: si es Sí, **Activar modo de concentración** «Ladrillo» y **Establecer filtros de color** (activar); si no, lo mismo desactivando. El modo de concentración «Ladrillo» (Ajustes → Concentración) es el que deja la pantalla de inicio en una sola página con lo esencial; los filtros de color en escala de grises se eligen una vez en Accesibilidad.

Con el ladrillo puesto, cualquier app vigilada (con su automatización «Abrir app», ver «Tiempo de uso») abre Tom en una pantalla sin **Entrar**: solo se sale volviendo a la pegatina, o en **Ajustes de Tom → Ladrillo** con la salida de emergencia. Tom manda cada rato (inicio, fin y cuántas veces intentaste abrir algo) a `POST /api/ladrillo`; si no hay red, lo reintenta al abrir Tom. Sin cuenta de pago no hay API de Tiempo de uso: solo se bloquea lo que está vigilado. Código en `Hoy/Ladrillo.swift`.

Mientras dura, la isla dinámica y la pantalla de bloqueo enseñan «Ladrillo» con el rato subiendo y los intentos; Tom avisa a los 30 min, 1, 2, 3, 4, 6 y 8 h, y al quitarlo manda el resumen («1 h 20 min sin distracciones · 3 intentos (Instagram 2, TikTok 1)»). La acción es un `LiveActivityIntent` para poder poner la isla desde Atajos.

Lo que iOS no permite: quitar la **biblioteca de apps** (la página de la derecha) ni cambiar el estilo de los iconos según el modo de concentración. Lo frenado tampoco se abre desde la biblioteca ni desde Spotlight, porque la automatización salta igual. Para que cambie el aspecto sin poner toda la pantalla en grises: en el modo de concentración «Ladrillo», enlaza una **pantalla de bloqueo propia** (con su fondo de inicio, por ejemplo negro liso) y, si quieres, añade al atajo **Establecer aspecto → Oscuro**.
## Ajustes de Tom desde el icono

Mantén pulsado el icono de Tom → **Ajustes de Tom**. Ahí están las claves, Salud, los avisos, el uso de apps y **Diagnóstico → Comprobar conexión**: la firma (app group, Salud), las claves y si el servidor contesta (con qué código y en cuánto). Si algo sale con ✗, manda una captura.

## Planificador (`Hoy/Nativo/Pendientes/Proyectos/`)

El planificador de proyectos (31/12), lo mismo que `/proyectos.html` de la web; el servidor es `proyectos.py` de todo
(cada proyecto, una nota `Planificador/X.md` del vault; formato y reglas en «31/12 — Planificador de proyectos» de
`~/todo/docs/funciones.md`). Es la cuarta pestaña de Pendientes, **Proyectos** (`PantallaPendientes.Seccion.proyectos`).
- `ListaProyectosVista`: los proyectos por horizonte (Ahora, Este mes, Futuro) con su anillo de lo hecho; arriba
  «Nuevo proyecto» (`HojaNuevoProyecto`) y «Hoja de ruta» (`RutaProyectosVista`, una agenda con hitos y fechas límite).
- `ProyectoVista`, a pantalla completa: anillo, nombre (tocar lo cambia), lo que le queda y el menú ··· (horizonte, fecha
  límite, Obsidian, archivar). Pestañas Tareas (por estado; el círculo la tacha), Ruta (`TiraHitos`, hitos y fecha
  límite: `HojaHito`, `HojaLimite`) y Notas (texto libre; se guarda al salir del campo). Sin tareas, ofrece «Empezar con
  Claude» (`HojaEmpezar`: la propuesta, quitar lo que no quieras o «Rehacer» con un cambio) o «Empezar sin tareas».
- `HojaTareaProyecto`: estado, título, descripción, estimación (`1h30`, `45m`; atajos 15m–4h), fecha y subtareas. Guarda
  al cerrar con «Listo» y antes de mover el estado o tocar una subtarea (el servidor cambia los ids al editar).
- `DatosProyectos`: `GET /api/proyectos` y `/api/proyecto?id=` con copia sin red; los cambios necesitan red (no van a la
  cola) y el servidor devuelve el proyecto entero. La propuesta de Claude usa su propia petición, con 200 s de espera
  (las demás, 20 s).

## Notas rápidas y apuntar (`Hoy/Nativo/Notas/`)

Las **notas rápidas** son ideas sueltas que no son tareas (viven en `Notas rápidas.md` del vault, como en la web
`/notas.html` y la app de escritorio). Las que acaben siendo tareas se pasan a Pendientes.
- `PantallaNotas`: una hoja sobre Pendientes (botón **Notas** de la cabecera, o un enlace a `/notas.html`, que abre
  Pendientes con la hoja: `Navegador.verNotas`). Apuntar arriba; deslizar a la derecha (o la flecha) la pasa a
  Pendientes y a la izquierda la borra, las dos con «Deshacer». API: `GET /api/notas`, `POST /api/nota`, `/api/nota/borra`,
  `/api/nota/restaura`, `/api/nota/tarea` (`DatosNotas`).
- `HojaApuntar`: la caja rápida, encima de todo y con el teclado ya fuera: **Nota rápida** o **Pendiente** (sin fecha o
  «Para hoy»). Intro guarda y se cierra. Sin red, a la cola de siempre (una nota apuntada sin red sale «Sin enviar» y no
  se puede borrar ni pasar a tarea hasta que salga).
- Se abre con `hoy://apuntar?tipo=nota` o `?tipo=tarea`, con el widget **Apuntar** y con el control **Apuntar nota**.
  Un widget o un control no pueden pedir texto: corren `AbreApuntarIntent`, que abre Tom y, como «Habla con Tom», deja
  una marca en el app group (`Navegador.abreApuntar` / `recogeApuntar` al activarse) por si corre en el proceso del widget.
- **Widget «Apuntar»** (`HoyWidget/ApuntarWidget.swift`, kind `HoyApuntar`): pequeño (Nota y Pendiente, uno encima de
  otro), mediano (los dos lado a lado) y en la pantalla de bloqueo (circular: nota; rectangular: los dos botones).
- **Siri y Atajos**: la acción **Apuntar una nota** (`ApuntaNotaIntent`) está en Atajos > Tom, y **Apuntar una tarea** ya
  estaba. «Apunta una nota en Tom» no tiene frase propia de Siri porque ya hay 10 `AppShortcut` (el máximo de iOS): para
  dársela habría que quitar otra en `Hoy/Atajos.swift`.

## Inversiones (`Hoy/Nativo/Inversiones/`)

Una sección de la barra (`/inversiones.html`) con lo de la web: tu cartera real de invest (01/12: las operaciones se
apuntan o importan allí; aquí no hay pestaña Operaciones ni Explorar), los precios de Yahoo y la review del domingo. **Las cuentas las hace el servidor** (`inversiones.py`: FIFO, la serie frente a la referencia, la
proyección): Tom solo pinta `GET /api/inversiones`, así que la web y el iPhone nunca dan cifras distintas.

- `DatosInversiones`: el informe (con su copia de Local, sin red) y lo que escribe (precios y perfil, con red).
  `informe.invest` dice de qué cartera de invest sale (`sincronizada`); `PerfilInv.riesgo` es el perfil del comité de invest.
  `DineroES` formatea el dinero como la web; `ColoresInv.serie` son los `--serie-N` de calma.css.
- `CarteraInversiones`: cifras (la «Ganancia total» cuenta lo ya vendido: `total.resultado`, 17/12), evolución (valor, lo metido y «todo en la referencia», con selección al tocar), las
  posiciones (su ficha, `HojaPosicionInv`, con el precio de tres años, el coste medio, tus operaciones y «Ver en invest»,
  que abre su ficha dentro de Tom)
  y el reparto; bajo las posiciones, «Ya vendidas» (`vendidas`: cerradas con ganancia o pérdida). Debajo de las cifras, de qué cartera de invest sale y cuántas provisionales esperan a llegar allí.
- **«Abrir invest»** (04/12, arriba a la derecha): invest.yagotg.dev entera dentro de Tom, a pantalla completa
  (`WebInvest.swift`, un WKWebView; no es un port). Cada carga de la página lleva el service token de Tom y Access
  contesta con su cookie, que sirve para las peticiones de dentro; una navegación sin cabeceras se repite con ellas
  (salvo los cambios de `#`, que son rutas de la propia página). El login de invest se hace una vez y queda guardado
  en WebKit. Atrás deslizando o con «‹», recargar tirando hacia abajo; lo que no es de invest (noticias, SEC) va a Safari.
- `ReviewInversiones`: el Markdown de la review partido en bloques (`LectorMD`): encabezados, párrafos, listas,
  tablas que se desplazan de lado y los bloques ```grafica (tarta, barras o líneas) con Swift Charts.
- `ImpuestosInversiones`: lo que te quedaría si vendes hoy, la renta del año, consejos y las ventas para la declaración
  (todo de `informe.fiscal`, calculado en el servidor).
- `PatrimonioInversiones` (01/12): la carta Patrimonio de Cartera (`informe.patrimonio`: saldos de Santander, N26 y
  Trade Republic por Enable Banking + la cartera de invest), con «Conectar», «Renovar» (abre el banco) y «Actualizar saldos».
- `PerfilInversiones`: el contexto que lee la review (y dónde tributas y las pérdidas de años anteriores). Sincronizada,
  el perfil de riesgo (tolerancia 1-5, horizonte, caída, máximo por empresa) se guarda en invest y la referencia es la suya.
- `PlanesInversiones` (19/11): «Invertido este ciclo» (de `/api/gastos/resumen`, sin meta desde el 09/12), los planes de ahorro (el servidor
  apunta la compra sola cada mes; `HojaPlanInv`) y las alertas de precio (`HojaAlertaInv`). `AvisosInversiones` ya no
  programa nada (01/01/2027: solo los avisos principales), solo borra los `inv.` que quedaran. Las alertas de precio, con
  Telegram callado, se apuntan en Sistema (`aviso.py` en la Pi). `LeccionInvCarta`: ya no sale en Tom (02/12, Yago: la lección se queda en la web).
- `MercadoInversiones` (19/11): pestaña Mercado (el informe del sábado, `/api/mercado`, con «Otras» semanas y lo que viene),
  `NoMiresInvCarta`/`NoMiresInvAjuste` (con `informe.mirar` false, Cartera sale borrosa hasta «Ver igualmente»; el ajuste,
  en Perfil) y `MultasInvCarta` (en Planes: activar, importes, últimas multas y crear el hábito «Aportar»).
- Calendario: «Mercados» (`RespuestaCal.mercado`) va aparte en `DatosCalendario.mercado` y solo se pinta con el botón de
  la gráfica (`verMercado`, guardado en `calMercado`); `visibles` es lo que pintan Mes, Semana y Agenda.
- `PreguntaInversiones` (19/11): pestaña Pregunta. `POST /api/inversiones/pregunta` y mira `/api/inversiones/preguntas`
  cada 3 s mientras alguna está «pensando» (el servidor contesta en un hilo). Los entrenos con `entreno` «carrera:…»
  (el plan de 5k en el calendario) abren carrera.html en vez de Entreno. Gastos: origen «correo».
- `/inversiones.html?review=fecha` (el enlace del aviso del domingo) abre esa review (`Navegador.reviewInversiones`).

## Calendario (`Hoy/Nativo/Calendario/`)

Una sección de la barra (`/calendario.html`, `hoy://calendario`) con lo de la web: eventos propios del calendario de todo,
y las tareas y recordatorios de Pendientes que tienen fecha. **Tom no usa EventKit**: la Pi copia cada evento a Google
Calendar y a iCloud (solo de ida); Tom enseña el estado de esa copia.
- `DatosCalendario`: `GET /api/calendario?desde&hasta` por rangos de unas 13 semanas alrededor del mes (siempre el mismo
  rango para el mismo mes, así la copia sin red se encuentra). Crear, cambiar y borrar eventos va por la cola
  (`/api/evento`, `/edita`, `/borra`; deshacer con `/restaura`, solo con red). Tareas y recordatorios, por `/api/tarea`
  (con hora es un recordatorio: avisa el bot por Telegram) y se tachan con `/api/tarea/hecha`.
- `PantallaCalendario`: vistas **Mes** (puntos por calendario y la agenda del día tocado), **Semana**, **Día** y **Agenda**
  (los próximos 60 días). «+» crea un evento en el día elegido; mantenerlo pulsado deja elegir tarea o recordatorio.
- `RejillaHorasCal`: semana y día por horas. Tocar un hueco crea un evento a esa media hora; mantener pulsado un evento y
  arrastrarlo lo mueve (de 15 en 15 min, y de día en la semana). Mover o cambiar un evento que se repite cambia la serie.
- `HojaEventoCal`: evento (todo el día, inicio y fin, varios días, calendario con su color, repetición con fecha de fin,
  aviso, lugar, nota), tarea con fecha o recordatorio. Si la copia a Google o iCloud falla, sale aquí y con un icono.
- Atajos: **Apuntar un evento** (`ApuntaEventoIntent`: texto, cuándo, todo el día, duración). Sin frase de Siri propia:
  ya hay 10 `AppShortcut`.

## Trabajar en paralelo (ramas nativo/*)

- Cada bloque de trabajo va en su rama `nativo/<tema>`. Un push a `nativo/**` compila en Actions **sin publicar**; si
  falla, el registro queda en la release `ios-log-nativo-<tema>` (descargable sin sesión). Solo `main` publica `Tom.ipa`.
- Una sección nueva en nativo: su vista en `Hoy/Nativo/<Seccion>/` y **una línea** en `Hoy/Nativo/Registro.swift`.
  `Navegador.nativas` se rellena desde ahí al arrancar; Pestanas y la barra no hay que tocarlas.
- Los colores, letras, esquinas y muelles salen de `Tema` (Hoy/Tema.swift y Aspecto.swift); ninguna vista pone colores a mano.
- Las peticiones van por `API` (Compartido/API.swift) con las claves de siempre; lo que deba funcionar sin red, por la
  cola de `Local`/`Sincro` como Hoy y Hábitos.

## Rachas: descansos, vacaciones, comodines y avisos (`Hoy/Nativo/Rachas/`)

La racha la cuenta **solo el servidor** (`rachas()` en main.py, regla en `CLAUDE.md` → «Rachas»): Tom no cuenta nada, solo
suma el «hecho» de hoy a `base` para que marcar se vea al momento (también sin red).
- `DatosRachas`: `GET /api/rachas` (sin red, la copia de Local) y `POST /api/descanso`, `/api/comodin`, `/api/vacaciones`
  por la cola (idempotentes; el id de un periodo lo pone el iPhone).
- `BloqueRachas`: el bloque «Rachas» de Hoy (id `rachas`): «Mantén tu racha de 12 días» con un botón por hábito que la
  salva, «Descansar hoy», «Usar comodín», rachas vivas y lo que falta para el siguiente hito (7, 14, 30…).
- `HojaDescansos`: descansar hoy (por hábito o todos), comodines al mes y periodos de vacaciones/enfermedad. Desde Hoy,
  Hábitos (menú Editar) y el editor de hábitos. En la semana de Hábitos, los días libres llevan su icono (hoja, cama,
  sombrilla, copo) y la racha congelada sale con un copo.
- `AvisosRacha`: la última llamada (Configurar → Avisos de racha: activar, hora, hitos; el de media tarde se quitó el
  01/01/2027); la última llamada va dentro del cierre del día (`ListaAvisos`, misma hora), con su lista. Botones Hecho / Usar comodín / Descansar hoy en la de la tarde. Lo programa
  `Avisos.programa()`.
- `CelebracionHito`: `.celebraHitos()` en Hoy y Hábitos: llama que crece, número que sube y el confeti de `CelebracionDia`.

## Paridad con la web

Repaso función a función de cada página web contra su pantalla de Tom (13/11). Hecho en nativo en esta tanda:

| Web | Faltaba en Tom | Ahora |
|---|---|---|
| Gastos | Crear, editar y borrar viajes (moneda y cambio, compartido, saldar, gastos del viaje) | Hecho (`ViajesGastos.swift`) |
| Gastos | Hucha de viajes: lo que apartas, sugerencias y plan ciclo a ciclo | Hecho |
| Gastos | Cuánto cobras y día de cobro | Hecho (`AjustesGastos.swift`) |
| Gastos | Editar y borrar ingresos | Hecho (`IngresosGastos.swift`) |
| Gastos | Día y moneda al apuntar, deshacer lo apuntado, reparto en el editor | Hecho |
| Hoy | Tarjeta «Tu año» (mapa del año) | Hecho (`BloquesHoyWeb.swift`, bloque `anio`) |
| Hábitos | Calendario del mes (mapa de calor, marcar y planificar cualquier día) | Hecho (`Habitos/CalendarioHabitos.swift`) |

Ya estaban a la par: Pendientes, Documentos, Ajustes (la apariencia y las pantallas están en Configurar), Entreno
(el aviso push de la web no aplica: Tom avisa en local), Carrera y Salud (solo lectura en la web).

Segunda tanda (también hecho):

| Web | Ahora en Tom |
|---|---|
| Hábitos → tira de 28 días | Tarjeta «Rachas» bajo los hábitos (`Habitos/TiraRachas.swift`): 28 días (o 4 semanas si es semanal), racha y constancia a 30 días |

**16/11 — Board en Pendientes** (`Pendientes/BoardPendientes.swift`, como el de la web): una píldora por estado (por
hacer, activa, bloqueada, hecha), filtro por proyecto, deslizar para pasar a la siguiente columna, ficha (estado,
proyectos, fecha, subtareas de una historia) e historial de los ciclos de 3 semanas. Mover es `POST /api/tarea/estado`,
que va a la cola sin red como las demás tareas. Desde el 16/11 Pendientes abre en la lista de siempre (el estado se cambia en la hoja de cada tarea
o con «Mover a») y el board es `BoardHorizontal`: pantalla completa en horizontal, arrastrar entre columnas. **Comida se retiró** (la pantalla, su bloque de Hoy y sus operaciones).

Lo que queda:

| Web | Falta | Esfuerzo |
|---|---|---|
| Gastos | Sin red, cambiar ingreso, día de cobro, hucha o viajes no recalcula las cuentas del ciclo hasta que llega (las calcula el servidor) | Medio: recalcular `resumen()` en el iPhone |

## 20/11

- **Hábitos de 1 vez por semana o menos** (Limpiar, Regar, Escalar quincenal, Aportar): al marcarlos cuentan como hechos
  hasta el día antes de que vuelvan a tocar (`cubierto` en `/api/hoy`; círculo tenue y «hecho · hasta el 28/11»).
- ~~**El hábito del móvil se marca solo con el Freno**~~ (quitado el 02/01/2027: Tom ya no mide): `Freno.sincroniza()` manda el rato de cada app frenada de los
  últimos 8 días a `POST /api/pantalla/dias` al cerrar una app («App cerrada») y al abrir Tom.
- ~~Inversiones → Explorar~~: quitado el 01/12 (repetía el Discover de invest).

## 20/11 (2)

- **Claude** (sección nueva de la barra, `Nativo/Claude/PantallaClaude.swift`): un Claude que sabe todo lo tuyo y puede
  leer el vault y buscar en la web (`/api/charla`). Conversaciones con hilo; se contesta en el servidor y se mira cada 3 s.
- **Tu año en números** (`Nativo/Anio/PantallaAnio.swift`, ruta `/anio.html` sin entrada en la barra): se abre tocando
  «Tu año» en Hoy.
- **Uso**: cada sección (y cada vista de Inversiones) que abres va a `POST /api/uso` (`Uso.apunta`, en Pestanas.swift).
- ~~**Freno de noche**~~: quitado el 16/12 con el freno (ahora, Tiempo de inactividad de iOS).

## 01/01/2027 — El planificador conectado y pocos avisos

- **Hoy**: la casilla «Proyecto de ahora» (`proyectos.ahora`, gráfica `proyecto` en `HubWidgets.swift`; `ProyectoSerie` en
  `HubDatos.swift`): anillo, nombre, siguiente paso y el próximo hito o la fecha límite. Se pone una vez arriba del todo
  (`hubProyectoPuesto`); el detalle lleva «Abrir el proyecto».
- **`/proyectos.html`** en `Navegador`: Pendientes en su pestaña Proyectos (`abreProyecto`); con `?p=Nombre`, ese proyecto a
  pantalla completa (lo recoge `ListaProyectosVista`).
- **Calendario**: los hitos con fecha y las fechas límite (`ProyectoCal` → `EventoCal` con `proyecto`, calendario
  «proyectos», siempre a la vista y de solo lectura; tocarlo abre el proyecto).
- **Avisos**: ver arriba («Avisos», en la configuración). El día de cobro es `Avisos.avisoDeCobro`.

## 02/01/2027 — Tiempo de uso con una captura

Tom deja de medir las apps. El tiempo de uso llega con la captura semanal de Tiempo de uso, compartida o con la acción
**Mandar tiempo de uso** de Atajos, y se ve en Salud → Móvil. Fuera: la medida de «Abrir app» y «App cerrada», los
«¿sigues?», el envío a `/api/pantalla/dias` y los límites por app de Ajustes. Ver «Tiempo de uso».
