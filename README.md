# Tiler

App de barra de menús para macOS que coloca la ventana activa en tercios, mitades o en el centro de la pantalla, con atajos o desde un selector visual.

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

El icono de la barra abre una rejilla con un dibujo por comando. Al pasar el puntero, la línea de arriba dice el nombre y el atajo; un clic coloca la ventana que esté delante. Mientras no se señala nada, esa línea dice de qué app es la ventana que se va a mover.

## Ajustes

Se abren desde el menú (⌘,) o abriendo Tiler otra vez cuando ya está en marcha.

- **Shortcuts:** clic en un atajo y se pulsan las teclas nuevas. Delete lo quita y Esc cancela. Un atajo solo vale para un comando: dárselo a otro se lo quita al primero. Si otra app ya lo tiene, la fila lo avisa.
- **Sizes:** el hueco entre ventanas y alrededor de la pantalla (0 a 24 pt), cuánto ocupa Expand (70 a 100 %) y cuánto ocupa Center (40 a 80 %).
- **Launch at login** y **Restore Defaults**.

Los valores se guardan en las preferencias de la app (`defaults read com.pdepablo.tiler`).

## Compilar y abrir

```bash
./build.sh
```

```bash
open build/Tiler.app
```

Solo hacen falta las Command Line Tools; no hace falta Xcode. `build.sh` compila para Apple silicon, dibuja el icono, firma y pasa las comprobaciones de geometría (`Tiler --selftest`).

La primera vez hay que activar Tiler en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Sin ese permiso no puede mover ventanas.

`build.sh` firma con el certificado local «P de Pablo Local Signing» del llavero de inicio de sesión, así que el permiso se conserva al recompilar. En un Mac sin ese certificado la app se firma ad hoc: macOS la trata como nueva en cada compilación y hay que quitar Tiler de la lista de Accesibilidad y añadirla otra vez. `SIGN_ID="nombre" ./build.sh` firma con otra identidad.

## Desde la terminal

Con Tiler abierta, el mismo ejecutable le pasa órdenes y escribe lo que ha pasado:

```bash
build/Tiler.app/Contents/MacOS/Tiler status
```

```bash
build/Tiler.app/Contents/MacOS/Tiler left-half
```

- `status` dice si tiene permiso de Accesibilidad, dónde está el icono y qué atajos ha rechazado el sistema.
- `shortcuts` lista el atajo de cada comando.
- `settings` abre la ventana de ajustes.
- El id de un comando (`first-third`, `center-third`, `last-third`, `restore`, `left-half`, `right-half`, `expand`, `center`) mueve la ventana que esté delante y devuelve de dónde a dónde.

Para revisar la interfaz sin abrirla, `Tiler --render-ui <carpeta>` dibuja la rejilla del menú y la ventana de ajustes en PNG.

## Icono

Una pieza alta a la izquierda y dos a la derecha, desiguales, un poco giradas y con esquinas de squircle. En el icono de la app cada pieza es una lámina de cristal a su altura: la alta casi opaca y las otras dos más claras. Cada una deja ver, esmerilado y un poco curvado, lo que tiene debajo; el canto recoge la luz arriba a la izquierda y la suelta abajo a la derecha, y debajo proyecta su sombra y un poco de luz. Todo en grises, sin color. macOS añade encima el brillo del contorno. La barra de menús usa el mismo dibujo en plano. Todo sale de `Sources/Icon.swift`; los valores del cristal están en `Icon.Glass`.

## Código

| Archivo | Qué hace |
| --- | --- |
| `Sources/Layout.swift` | Los comandos, sus atajos de fábrica y la geometría |
| `Sources/Settings.swift` | Lo que se guarda: atajos, hueco y tamaños |
| `Sources/WindowMover.swift` | Lee y mueve la ventana activa con la API de Accesibilidad |
| `Sources/HotKeys.swift` | Atajos globales |
| `Sources/Picker.swift` | La rejilla del menú y los dibujos de cada posición |
| `Sources/SettingsWindow.swift` | La ventana de ajustes (SwiftUI, solo se carga al abrirla) |
| `Sources/AppDelegate.swift` | El menú de la barra y el arranque |
| `Sources/Icon.swift` | El icono de la barra de menús y el del `.app` |
| `Sources/Remote.swift` | Las órdenes que llegan desde la terminal |
| `Sources/SelfTest.swift` | Comprobaciones de geometría |

Para añadir una posición basta una línea en `Commands.all` de `Layout.swift`: aparece en el menú, en Ajustes y en la terminal.
