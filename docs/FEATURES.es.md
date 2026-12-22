<!-- SPDX-License-Identifier: Apache-2.0 -->
# Qué hace Trailwarden

La lista completa. El [README](../README.es.md) muestra los que verás el primer día; el resto está aquí, con las mismas palabras, y al final una nota sobre cómo se lee el historial de cada agente.

- **Bandeja de entrada** — los hallazgos que aún no has visto, los peores primero. Márcalos como Revisado, Esperado en este proyecto o Falsa alarma; la insignia de la barra de menús cuenta solo los críticos sin revisar.
- **Permisos** — di que un comando, una regla en un proyecto, un patrón o una regla en todas partes está bien, por un día, 30 días o para siempre. Lo permitido nunca notifica y no entra en la bandeja. La pestaña Reglas los lista.
- **Títulos** — las sesiones se nombran por su tema y la barra lateral las agrupa en Hoy, Ayer, Esta semana, Anteriores. Si desaparece el archivo de origen, la sesión se queda, marcada "Origen borrado — conservado en Trailwarden".
- **Archivo (desactivado por defecto)** — una copia comprimida de las transcripciones de Claude Code, Codex, Gemini CLI y Copilot, para que la limpieza del agente no las borre. Privado (0600/0700), solo añade, en `~/Library/Application Support/Trailwarden/Archive/`.
- **Retención** — el registro se conserva para siempre por defecto; en Ajustes puedes elegir 1 año o 90 días.
- **Búsqueda** — ⌘K en cualquier pestaña encuentra un mensaje en todas las sesiones y muestra el pasaje con tus palabras resaltadas. Filtros: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) y «frases entre comillas». Copiar comando copia el comando que retoma la sesión; Abrir salta a la sesión.
- **Turnos** — una sesión se lee como «Tú: …», las acciones que siguieron (ediciones, comandos, avisos) y «Agente: …». Despliega un turno para ver sus acciones; el flujo en bruto queda a un toque.
- **Cambios** — cada edición se guarda como un diff enmascarado (máximo 16 KB), con la petición que la provocó; una sesión lista los archivos que cambió.
- **Hecho fuera del proyecto** — LaunchAgents, crontab, archivos de arranque del shell, `~/.ssh`, `~/.aws`, ajustes de agentes, instalaciones globales y borrados fuera del proyecto, en la sesión y en Panorama. Nunca una notificación.
- **¿Se aplicó tu protección?** — Trailwarden lee las listas de denegación que has definido (Claude Code `permissions.deny`, exclusiones de herramientas de Gemini CLI) y guarda una instantánea enmascarada de lo que estaba en vigor y cuándo. Si un agente ejecutó algo que tu propia lista debería haber detenido, "Tu protección no se aplicó" (R30) es crítica y avisa por defecto; una excepción la silencia, y "Puedes hacer que Claude Code bloquee esto" ofrece entradas de denegación como texto para copiar, cada una con una casilla; nunca se sugieren comandos de uso diario. Las protecciones solo se leen, nunca se escriben. Codex no tiene lista de denegación, así que no tiene R30.
- **Modos de sesión** — una insignia muestra si una sesión se ejecutó Sin supervisión, en un Sandbox o en Auto (el modo habitual no muestra ninguna); Panorama indica qué parte de las sesiones con modo conocido se ejecutó sin supervisión.
- **Avisos en palabras claras** — cada aviso dice qué pasó («Se instaló y abrió un programa») y pertenece a uno de seis tipos: borrado, contraseñas y claves, instalar y ejecutar programas, ajustes y seguridad del Mac, control de los agentes, cambios en internet. La bandeja se filtra por un tipo; Copiar pone el aviso y su explicación en el portapapeles, listo para preguntar a un asistente de IA qué significa.
- **¿Y ahora qué?** — cada hallazgo trae pasos sencillos para recuperarte, algunos con un comando para copiar. Trailwarden nunca los ejecuta.
- **Secuencias** — un secreto leído y enviado a un host no local, una ráfaga de borrados, movimientos repetidos al mismo sitio: avisos dentro de una sesión, nunca una notificación.
- **Sesión terminada (desactivado por defecto)** — Ajustes › Vigía en vivo › "Avisarme cuando termine una sesión larga": una nota cuando una sesión sin supervisión de al menos 30 minutos y 50 acciones lleva 10 minutos en silencio, con sus comandos, archivos cambiados, avisos y un coste estimado.
- **Un tema de macOS** — Ajustes › Apariencia › Tema: Papel (por defecto) o macOS, que sigue tu color de énfasis y "Aumentar contraste".
- **Vigía en vivo**: FSEvents avisa a Trailwarden en cuanto un agente añade algo a su
  transcripción; se analizan las líneas nuevas, se ejecutan las reglas y un hallazgo
  crítico se convierte en una notificación de macOS. Si haces clic en ella, Sesiones se abre en ese evento.
  Sin sondeo, sin daemon y sin enviar nada a ningún sitio. El mismo flujo está disponible en la
  terminal: `trailwarden watch`.
- **38 reglas de riesgo**: borrados destructivos, `curl … | sh`, lecturas de secretos y del
  llavero, claves de API pegadas en un comando, `--dangerously-skip-permissions`,
  `git commit --no-verify`, persistencia con launchd/cron, ediciones de los archivos de arranque del shell y de los
  ajustes de agentes, ediciones de workflows de CI, `DROP TABLE`, `terraform destroy`, borrado
  de disco, shells inversas, Gatekeeper/SIP desactivados, un agente que borra sus
  propias transcripciones, software instalado para todo el Mac y luego abierto, y un agente
  que siguió después de que su app le dijera que continuara mientras nadie miraba.
  Cada regla de un solo comando es un dato en [`rules.json`](Sources/TrailwardenCore/Resources/rules.json)
  y tiene una tabla de comandos que deben coincidir y que no deben coincidir.
- **Agent blame**: `trailwarden who src/App.swift` lista todos los agentes que
  modificaron, leyeron o ejecutaron un comando sobre un archivo, del más reciente al más antiguo, con el comando para
  retomar la última sesión que lo modificó. También funciona con carpetas.
- **Sesiones**: todas las sesiones, todas las llamadas a herramientas, agrupadas por proyecto, con la
  rama y el directorio de trabajo en que se ejecutó el agente.
- **Control en CI**: `trailwarden scan --since 1d --fail-on critical` termina con código 1 cuando hay un
  hallazgo igual o superior al umbral dentro del intervalo.
- **Exportación de auditoría**: `trailwarden export --md` genera un registro legible y enmascarado
  para un intervalo de fechas (se enmascaran claves de API, tokens, claves privadas y bloques largos de base64;
  las rutas del directorio personal se abrevian a `~`).
- **Panorama**: el trabajo de los agentes en un periodo (7, 30, 90 días o Todo) en una página: comandos, ediciones, archivos modificados, quién hizo el trabajo, los archivos más modificados y los hallazgos que merecen un vistazo; «Copiar resumen» te da solo recuentos y nombres de reglas, seguro para pegar. Además, un gráfico de tokens apilado por agente, un desglose por agente y modelo, y un coste «equivalente en API» por sesión y por proyecto. Es una estimación, no una factura: con una suscripción los mismos tokens cuestan otra cosa. Los precios vienen incluidos, se pueden actualizar a mano y el precio que tú pongas (o marques como gratis) siempre manda. La cuota también sale de las transcripciones y se marca como estimada: ocupación del límite de Codex y hora de reinicio, y episodios de «límite de uso alcanzado» de Claude Code. Si no hay nada que mostrar, se oculta.
- **Lo que te queda, si preguntas**: guarda una clave de API en Ajustes y «Consultar ahora», en Panorama, muestra lo que queda en opencode Go, DeepSeek, OpenRouter, Kimi, MiniMax, Vercel AI Gateway, Novita o Synthetic: la parte usada de cada ventana y cuándo se restablece, o el saldo y, según las últimas consultas, cuánto durará más o menos. Una petición por clic al propio servicio; la clave queda en el llavero de macOS. OpenAI, Anthropic y Google no están: solo muestran el saldo a la clave de administración de una organización, o no lo muestran.
- **De un vistazo**: Panorama muestra tres gráficos (Tokens por agente, Coste a precios de API, Reglas activadas), con el total en el centro y la cantidad al pasar el cursor, los tokens diarios por agente también al pasar el cursor, las listas largas plegadas tras «Mostrar todo (N)», y los mosaicos de críticos y avisos abren la bandeja filtrada por ellos.
- **Retomar**: el comando exacto para continuar desde una sesión (`claude --resume`,
  `codex resume`, `gemini --resume`, `opencode --session`, `hermes --resume`),
  entrecomillado y listo para copiar.
- **Servidor MCP**: `trailwarden-mcp` habla JSON-RPC por stdio para que otros agentes
  puedan hacer las mismas preguntas (`search_events`, `list_sessions`, `get_event`,
  `file_history`, `audit_summary`, `search_sessions`, `session_summary`). `file_history` permite a un agente comprobar quién más
  trabaja en un archivo antes de editarlo. `search_sessions` devuelve al agente que pregunta pasajes breves y enmascarados de tus mensajes. Ajustes › Para tus agentes muestra la línea para añadir el servidor a Claude Code, Codex o Cursor, con Copiar; Trailwarden nunca edita sus archivos.
- **Pensado para el uso diario**: arranque al iniciar sesión (si falla, se muestra), tamaño de texto Estándar, Grande o Más grande, y filas sencillas por defecto: activa «Mostrar detalles técnicos» para ver los ids de regla, los nombres de herramienta y los errores en bruto. VoiceOver lee cada fila como una frase, y la lista de Sesiones se maneja con ↑/↓, ⏎, Esc y ⌘C.

El «code mode» más reciente de Codex envuelve cada llamada en un pequeño programa de JavaScript;
Trailwarden extrae de él los comandos de shell y los archivos modificados con parches, de modo que
Sesiones muestra `git push --force` y no `text(await tools.exec_command({cmd:…`.
Codex comprime las sesiones antiguas a `.jsonl.zst`; Trailwarden también las lee,
con el decodificador oficial de Zstandard incluido (sin instalar nada más), así que meses de
historial de Codex no faltan en Sesiones.

Los agentes que guardan su historial en SQLite (Hermes: `~/.hermes/state.db`, opencode:
`~/.local/share/opencode/opencode.db`) se leen de forma incremental mediante una
marca de agua, de modo que un análisis solo procesa lo nuevo. Solo se leen las tablas de historial;
la tabla `credential` de opencode nunca se abre.

Cursor guarda sus conversaciones de agente en la base de datos de estado del editor
(`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`).
Trailwarden lee solo los registros de conversaciones y pasos que contiene (`composerData:*`,
`bubbleId:*`), nunca los ajustes del editor ni los datos de inicio de sesión almacenados junto a ellos.
El agente de GitHub Copilot (la CLI de Copilot y la app de Copilot) escribe un registro por
sesión en `~/.copilot/session-state/<id>/events.jsonl`; ese registro se lee
como cualquier otra transcripción. Copilot Chat dentro de VS Code todavía no se lee.

Es un **observador de solo lectura**: Trailwarden no ejecuta agentes, no los intercepta
y no modifica sus archivos. Lee `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot` y las bases de datos anteriores igual que lo harías tú, y mantiene su propio índice SQLite en
`~/Library/Application Support/Trailwarden/`.
