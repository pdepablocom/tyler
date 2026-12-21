# Tyler

App de barra de menús para macOS que coloca la ventana activa en tercios, mitades o en el centro de la pantalla, con atajos o desde un selector visual, y que guarda grupos de apps colocadas (workspaces) para volver a ponerlas con un atajo.

## Comandos

| Comando | Qué hace | Atajo |
| --- | --- | --- |
| First Third | Tercio izquierdo | ⌃⌥← |
| Center Third | Tercio central | ⌃⌥↑ |
| Last Third | Tercio derecho | ⌃⌥→ |
| Restore | Vuelve al tamaño anterior | ⌃⌥↓ |
| Left Half | Mitad izquierda | ⌃⌥⇧← |
| Right Half | Mitad derecha | ⌃⌥⇧→ |
| Expand | Casi toda la pantalla, centrada (90 %) | ⌃⌥⇧↑ |
| Center | Ventana pequeña en el centro (60 %) | ⌃⌥⇧↓ |

Los tercios van en las flechas con ⌃⌥; las mismas flechas con ⇧ hacen las mitades y los tamaños. Todos los atajos se cambian en Ajustes.

## El menú

El icono de la barra abre una rejilla con un dibujo por comando. Al pasar el puntero, la línea de arriba dice el nombre y el atajo; un clic coloca la ventana que esté delante. Mientras no se señala nada, esa línea dice de qué app es la ventana que se va a mover. Debajo están los workspaces guardados y «Save Windows as Workspace…».

## Workspaces

Un workspace es una lista de apps, cada una con su sitio: WhatsApp en el primer tercio y Slack en los otros dos, por ejemplo.

- **Guardar:** se colocan las ventanas como se quieran y se elige «Save Windows as Workspace…» en el menú, o «Save Current Windows as a Workspace» en Ajustes. Tyler guarda una ventana por app de las que se ven en esa pantalla; las que están tapadas por otras se quedan fuera. Si una ventana coincide con una posición (un tercio, una mitad), la guarda como esa posición; si no, la guarda tal cual está («As Saved»).
- **Aplicar:** con su atajo (el primero recibe ⌃⌥1, el segundo ⌃⌥2…), desde el menú o con Apply en Ajustes. Cada app va a su sitio en la pantalla que se esté usando; las que están cerradas se abren y se colocan en cuanto tienen ventana. La primera app de la lista queda delante.
- **Editar:** en Ajustes → Workspaces se cambia el nombre, el atajo y la posición de cada app, se quitan apps o se añade cualquiera de las que estén abiertas.

Límites: mueve una ventana por app (la principal); una ventana a pantalla completa se deja como está; y si la ventana de una app está en otro escritorio de Mission Control, macOS cambia a ese escritorio en vez de traerla, porque no hay forma pública de mover ventanas entre escritorios.

## Ajustes

Se abren desde el menú (⌘,) o abriendo Tyler otra vez cuando ya está en marcha. Tienen tres pestañas:

- **Shortcuts:** clic en un atajo y se pulsan las teclas nuevas. Delete lo quita y Esc cancela. Un atajo solo vale para un comando o un workspace: dárselo a otro se lo quita al primero. Si otra app ya lo tiene, la fila lo avisa.
- **Workspaces:** los grupos guardados.
- **General:** el hueco entre ventanas y alrededor de la pantalla (0 a 24 pt), cuánto ocupa Expand (70 a 100 %), cuánto ocupa Center (40 a 80 %), Launch at login y el botón que devuelve atajos y tamaños a los de fábrica (los workspaces no se tocan).

Los valores se guardan en las preferencias de la app (`defaults read com.pdepablo.tiler`). El identificador conserva el nombre con el que nació la app, Tiler: cambiarlo haría perder el permiso de Accesibilidad y los ajustes guardados.

## Compilar y abrir

```bash
./build.sh
```

```bash
open build/Tyler.app
```

Solo hacen falta las Command Line Tools; no hace falta Xcode. `build.sh` compila para Apple silicon, dibuja el icono, firma y pasa las comprobaciones de geometría (`Tyler --selftest`).

La primera vez hay que activar Tyler en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Sin ese permiso no puede mover ventanas.

`build.sh` firma con el certificado local «P de Pablo Local Signing» del llavero de inicio de sesión, así que el permiso se conserva al recompilar. En un Mac sin ese certificado la app se firma ad hoc: macOS la trata como nueva en cada compilación y hay que quitar Tyler de la lista de Accesibilidad y añadirla otra vez. `SIGN_ID="nombre" ./build.sh` firma con otra identidad.

## Desde la terminal

Con Tyler abierta, el mismo ejecutable le pasa órdenes y escribe lo que ha pasado:

```bash
build/Tyler.app/Contents/MacOS/Tyler status
```

```bash
build/Tyler.app/Contents/MacOS/Tyler left-half
```

- `status` dice si tiene permiso de Accesibilidad, dónde está el icono y qué atajos ha rechazado el sistema.
- `shortcuts` lista el atajo de cada comando.
- `settings` abre la ventana de ajustes.
- `workspaces` lista los workspaces guardados, `capture` dice qué ventanas guardaría ahora mismo (sin guardar nada) y `apply <nombre>` aplica uno.
- El id de un comando (`first-third`, `center-third`, `last-third`, `restore`, `left-half`, `right-half`, `expand`, `center`) mueve la ventana que esté delante y devuelve de dónde a dónde.

Para revisar la interfaz sin abrirla, `Tyler --render-ui <carpeta>` dibuja la rejilla del menú y las tres pestañas de ajustes en PNG.

## Icono

Una pieza alta a la izquierda y dos a la derecha, desiguales, un poco giradas y con esquinas de squircle. En el icono de la app las tres son láminas de cristal blanco, cada una a su altura sobre la placa: el canto recoge la luz arriba a la izquierda y la suelta abajo a la derecha, y debajo proyecta su sombra y un poco de luz. Todo en grises, sin color. macOS añade encima el brillo del contorno. La barra de menús usa el mismo dibujo en plano. Todo sale de `Sources/Icon.swift`; los valores del cristal están en `Icon.Glass`.

## Código

| Archivo | Qué hace |
| --- | --- |
| `Sources/Layout.swift` | Los comandos, sus atajos de fábrica, las posiciones de un workspace y la geometría |
| `Sources/Settings.swift` | Lo que se guarda: atajos, hueco, tamaños y workspaces |
| `Sources/WindowMover.swift` | Lee y mueve ventanas con la API de Accesibilidad; guarda y aplica workspaces |
| `Sources/HotKeys.swift` | Atajos globales |
| `Sources/Picker.swift` | La rejilla del menú y los dibujos de cada posición |
| `Sources/SettingsWindow.swift` | La ventana de ajustes (SwiftUI, solo se carga al abrirla) |
| `Sources/AppDelegate.swift` | El menú de la barra y el arranque |
| `Sources/Icon.swift` | El icono de la barra de menús y el del `.app` |
| `Sources/Remote.swift` | Las órdenes que llegan desde la terminal |
| `Sources/SelfTest.swift` | Comprobaciones de geometría |

Para añadir un comando basta una línea en `Commands.all` de `Layout.swift`: aparece en el menú, en Ajustes y en la terminal. Las posiciones que puede tomar una app en un workspace están en `Positions.all`.
