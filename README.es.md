<!-- SPDX-License-Identifier: Apache-2.0 -->

# Trailwarden

[![CI](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml/badge.svg)](https://github.com/tnalbant/trailwarden/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/tnalbant/trailwarden)](https://github.com/tnalbant/trailwarden/releases/latest) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) [![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)

[English](README.md) · [Türkçe](README.tr.md) · [Deutsch](README.de.md) · **Español** · [Italiano](README.it.md) · [Français](README.fr.md)

**Tus agentes pueden borrar su historial. Trailwarden lo conserva.**

**El registro de auditoría de tus agentes de programación.** Claude Code, Codex, Gemini CLI,
opencode, Cursor, GitHub Copilot y Hermes Agent ya anotan en tu Mac todo lo que hacen. Trailwarden lee
esas transcripciones, te avisa en cuanto un agente ejecuta algo arriesgado, muestra qué
agente tocó qué archivo y convierte un mes de trabajo de agentes en una sola página que puedes
leer, o entregar a otra persona, con los datos enmascarados.

Nada sobre tus agentes sale de tu máquina: sin cuenta, sin servidor, sin telemetría. Solo se conecta para tres cosas, y las tres son simples lecturas que tú pides: buscar actualizaciones, la lista pública de precios y, si guardas una clave de API de un servicio, lo que te queda de la cuota allí. Las tres se describen en [Privacidad](#privacidad).

```bash
brew trust tnalbant/trailwarden    # once: Homebrew asks before a third-party tap
brew tap tnalbant/trailwarden      # once
brew install --cask trailwarden    # app de la barra de menús
brew install trailwarden-cli       # CLI + servidor MCP
```

[DMG desde Releases](https://github.com/tnalbant/trailwarden/releases/latest) · [todos los métodos de instalación](docs/INSTALL.md) · [qué lo distingue](#qué-lo-distingue)

Un vistazo de 101 segundos a lo que hace:

https://github.com/user-attachments/assets/ec0de5a4-0ab7-476f-8e58-2060e3848f21

> Estado: **v1.5.0** — ve lo que un agente instaló y abrió por su cuenta, y cuándo siguió mientras nadie miraba; avisos en palabras claras, en seis tipos, listos para copiar y preguntar a un asistente; búsqueda en cada mensaje y ⌘K, turnos, tus protecciones comprobadas, Panorama con gráficos, cuota y coste, 36 reglas.
> Interfaz en inglés (EE. UU.), turco, alemán, español, italiano y francés.

![Panorama](docs/screenshots/report-light.png)

## Por qué

Un agente que ejecutó 400 comandos durante la noche deja tres cosas: archivos `.jsonl`
sin procesar, una conversación larga y una sensación vaga. Trailwarden responde a las preguntas
que hay detrás de esa sensación:

| Pregunta | Dónde |
|---|---|
| ¿Acaba de hacer un agente algo que yo habría detenido? | **Vigía en vivo**: una notificación en cuestión de segundos |
| ¿Qué agente cambió este archivo y cuándo? | `trailwarden who <file>` · panel de detalle · MCP |
| ¿Qué hicieron mis agentes este mes? | **Panorama** |
| ¿Puede fallar la CI cuando un agente hizo algo arriesgado? | `trailwarden scan --fail-on critical` |
| ¿Qué se ejecutó exactamente y cómo retomo esa sesión? | **Sesiones** + comando para retomar |


## Qué hace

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
- **Bandeja de entrada** — los hallazgos que aún no has visto, los peores primero. Márcalos como Revisado, Esperado en este proyecto o Falsa alarma; la insignia de la barra de menús cuenta solo los críticos sin revisar.
- **Agent blame**: `trailwarden who src/App.swift` lista todos los agentes que
  modificaron, leyeron o ejecutaron un comando sobre un archivo, del más reciente al más antiguo, con el comando para
  retomar la última sesión que lo modificó. También funciona con carpetas.
- **Búsqueda** — ⌘K en cualquier pestaña encuentra un mensaje en todas las sesiones y muestra el pasaje con tus palabras resaltadas. Filtros: `agent:` `project:` `rule:` `since:` (`7d`, `2w`, `today`, `yesterday`, `2026-11-20`) y «frases entre comillas». Copiar comando copia el comando que retoma la sesión; Abrir salta a la sesión.
- **Panorama**: el trabajo de los agentes en un periodo (7, 30, 90 días o Todo) en una página: comandos, ediciones, archivos modificados, quién hizo el trabajo, los archivos más modificados y los hallazgos que merecen un vistazo; «Copiar resumen» te da solo recuentos y nombres de reglas, seguro para pegar. Además, un gráfico de tokens apilado por agente, un desglose por agente y modelo, y un coste «equivalente en API» por sesión y por proyecto. Es una estimación, no una factura: con una suscripción los mismos tokens cuestan otra cosa. Los precios vienen incluidos, se pueden actualizar a mano y el precio que tú pongas (o marques como gratis) siempre manda. La cuota también sale de las transcripciones y se marca como estimada: ocupación del límite de Codex y hora de reinicio, y episodios de «límite de uso alcanzado» de Claude Code. Si no hay nada que mostrar, se oculta.
- **¿Se aplicó tu protección?** — Trailwarden lee las listas de denegación que has definido (Claude Code `permissions.deny`, exclusiones de herramientas de Gemini CLI) y guarda una instantánea enmascarada de lo que estaba en vigor y cuándo. Si un agente ejecutó algo que tu propia lista debería haber detenido, "Tu protección no se aplicó" (R30) es crítica y avisa por defecto; una excepción la silencia, y "Puedes hacer que Claude Code bloquee esto" ofrece entradas de denegación como texto para copiar, cada una con una casilla; nunca se sugieren comandos de uso diario. Las protecciones solo se leen, nunca se escriben. Codex no tiene lista de denegación, así que no tiene R30.
- **Control en CI**: `trailwarden scan --since 1d --fail-on critical` termina con código 1 cuando hay un
  hallazgo igual o superior al umbral dentro del intervalo.
- **Exportación de auditoría**: `trailwarden export --md` genera un registro legible y enmascarado
  para un intervalo de fechas (se enmascaran claves de API, tokens, claves privadas y bloques largos de base64;
  las rutas del directorio personal se abrevian a `~`).

Es un **observador de solo lectura**: sin hooks, sin proxy, sin interceptar, y nunca modifica los archivos de los agentes.

Los otros dieciocho —permisos, títulos, archivo, retención, turnos, cambios, secuencias, modos de sesión, retomar, accesibilidad y toda la superficie MCP— están en [`docs/FEATURES.es.md`](docs/FEATURES.es.md), junto a cómo se lee el historial de cada agente.

## Qué lo distingue

- **Código abierto, todo** — Apache-2.0, cabecera SPDX en cada archivo, y las reglas son datos que puedes leer y cambiar.
- **Un observador de solo lectura** — lee las transcripciones que los agentes ya escriben. Sin hooks, sin proxy, sin interceptar.
- **Nada se conecta a tus espaldas, forzado en CI** — una API de red en cualquier parte de `Sources/` fuera de los dos archivos autorizados hace fallar la compilación.
- **También comprueba tu protección** — tus listas de denegación se guardan y R30 dice cuándo una de ellas debería haber detenido un comando.
- **Un registro que puedes entregar** — `trailwarden export --md`: enmascarado, legible, para un rango de fechas.
- **Una app, tres accesos** — app de la barra de menús, CLI `trailwarden`, servidor `trailwarden-mcp`; seis idiomas de interfaz.

## Capturas de pantalla

En modo claro, en Sesiones, con los filtros y el inspector:

![Sesiones](docs/screenshots/timeline-light.png)

En modo oscuro, en Panorama:

![Panorama](docs/screenshots/usage-dark.png)

Todas las capturas se hacen sobre una base de datos inventada (`scripts/seed-demo.py`),
así que no aparece ningún proyecto real.

El primer corto, 21 segundos, de papel:

https://github.com/user-attachments/assets/b8307aa8-886a-447e-a963-74ed10bd1fda

## Instalación

| Método | Instala |
|---|---|
| `brew install --cask trailwarden` | app de la barra de menús |
| `brew install trailwarden-cli` | CLI + servidor MCP |
| DMG desde [Releases](https://github.com/tnalbant/trailwarden/releases) | app de la barra de menús |
| `npm install -g trailwarden-mcp` | servidor MCP |
| `git clone … && make install` | CLI + servidor MCP |

Consulta [docs/INSTALL.md](docs/INSTALL.md) (en inglés) para ver cada método, incluido cómo conectar
el servidor MCP a un cliente.

## Requisitos

- macOS 14 (Sonoma) o posterior
- Toolchain de Swift 6 (Xcode 16+) para compilar desde el código fuente

## Línea de comandos

```bash
trailwarden scan                           # index new transcript lines, list findings
trailwarden watch                          # live: print each finding as it happens
trailwarden who Sources/App.swift          # which agent touched this file
trailwarden scan --since 1d --fail-on warn # CI gate: exit 1 on a warning or worse
trailwarden export --md --since 7d > audit.md
trailwarden rules test "git push --force origin main"
trailwarden rules apply                    # re-run the rules over the whole index
trailwarden scan --include-reviewed       # incluye también los hallazgos ya revisados
trailwarden doctor --share                 # cifras para un informe de error: sin rutas, comandos ni nombres
trailwarden doctor --formats               # qué tipos de registro escriben tus agentes
trailwarden doctor
```

Códigos de salida: `0` sin hallazgos, `1` hallazgos iguales o superiores a `--fail-on` (por defecto `critical`),
`2` error de uso.

## Pruébalo sin tus propios datos

```bash
swift build
python3 scripts/seed-demo.py /tmp/trailwarden-demo.sqlite   # 30 invented days, real rules

# after `xcodegen generate` + an xcodebuild, point the app at the demo index:
TRAILWARDEN_DB=/tmp/trailwarden-demo.sqlite \
  "$(xcodebuild -project Trailwarden.xcodeproj -scheme Trailwarden -configuration Debug \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {print $2; exit}')/Trailwarden.app/Contents/MacOS/Trailwarden"
```

La CLI lee el mismo archivo: `trailwarden who --db /tmp/trailwarden-demo.sqlite src/router.ts`.

`TRAILWARDEN_DB` apunta la app, la CLI y el servidor MCP a otro índice: la demo, o una
copia hecha para un informe de error; en la línea de comandos, `--db` tiene prioridad. El vigía en vivo permanece desactivado con un índice así (escribiría tus
transcripciones reales en él) salvo que se defina `TRAILWARDEN_LIVE=1`.

## Desarrollo

```bash
swift build          # TrailwardenCore, trailwarden (CLI), trailwarden-mcp
swift test
xcodegen generate    # produces Trailwarden.xcodeproj for the menu-bar app
open Trailwarden.xcodeproj
```

El proyecto de Xcode se genera, no se versiona: la fuente de verdad es `project.yml`.
Instala XcodeGen con `brew install xcodegen`.

### Estructura

```
Sources/TrailwardenCore   parsers, event model, rule engine, store, redaction
Sources/CZstd             vendored Zstandard decompressor (BSD-3-Clause, unmodified)
Sources/TrailwardenCLI    `trailwarden` command line tool
Sources/TrailwardenMCP    stdio MCP server
Sources/TrailwardenApp    SwiftUI menu-bar app (driven by project.yml)
Tests/                  synthetic fixtures only — real transcripts are never committed
```

## Privacidad

Trailwarden está pensado para quienes no quieren que las transcripciones de sus agentes se suban
a ningún sitio. De ahí se derivan dos reglas que se verifican en la CI:

1. No hay código de red en `Sources/` salvo en dos archivos. El primero es la búsqueda de actualizaciones en
   `Sources/TrailwardenApp/Update/UpdateChecker.swift`, que se ejecuta cuando haces clic en
   el botón o con la frecuencia semanal/mensual que puedes activar en Ajustes (desactivada por
   defecto). La CI comprueba las dos mitades: una API de red en cualquier otro lugar rompe la compilación,
   y también la rompe que uno de esos archivos pierda su razón de ser. «Actualizar precios» es un GET
   del `prices.json` público de este repositorio, solo cuando haces clic.
   El segundo archivo, `Sources/TrailwardenApp/Balance/BalanceClient.swift`, no hace nada hasta que
   guardas una clave de API en Ajustes › Saldo y cuota restantes. Entonces «Consultar ahora» envía un GET
   con la clave a la dirección de ese servicio, y nada sobre tus agentes ni tu Mac. No hay ninguna
   programación. La clave se guarda en el llavero de macOS, solo en este Mac. El vigía en vivo usa
   FSEvents (notificaciones de cambios en archivos del kernel) y notificaciones locales;
   ninguno toca la red.
2. Ninguna transcripción `.jsonl` real en el repositorio; las pruebas usan solo fixtures
   sintéticos escritos a mano.

La base de datos del índice y todas las exportaciones se escriben con permisos `0600`. El modelo
de amenazas y el proceso para reportar problemas están en [THREATMODEL.md](THREATMODEL.md) y
[SECURITY.md](SECURITY.md) (en inglés).

## Licencia

Apache-2.0. Cada archivo fuente lleva una cabecera SPDX.

### Software de terceros

- [swift-argument-parser](https://github.com/apple/swift-argument-parser)
  (Apache-2.0), solo en la línea de comandos.
- [Zstandard](https://github.com/facebook/zstd) v1.5.7, solo el descompresor,
  Copyright (c) Meta Platforms, Inc. and affiliates, usado bajo la licencia
  BSD-3-Clause. El texto de la licencia está en
  [Sources/CZstd/LICENSE](Sources/CZstd/LICENSE) y se incluye dentro de la app como
  `Acknowledgements.txt`.
