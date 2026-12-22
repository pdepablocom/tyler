# Tyler

[English](README.md)

App de barra de menús para macOS que coloca la ventana activa en mitades, tercios o en el centro de la pantalla, con cuatro flechas, un panel flotante o un menú visual, y que guarda grupos de apps colocadas (workspaces) para volver a ponerlas con un atajo.

## Cuatro flechas y un panel

Hay cinco atajos que recordar. Cuatro son las flechas, y al pulsar otra vez la misma se pasa al tamaño siguiente:

| Atajo | Primera pulsación | Otra vez | Y otra |
| --- | --- | --- | --- |
| ⌃⌥← | Mitad izquierda | Tercio izquierdo | Dos tercios izquierdos |
| ⌃⌥→ | Mitad derecha | Tercio derecho | Dos tercios derechos |
| ⌃⌥↑ | Expand (90 % de la pantalla) | Tercio central | Center (una ventana más pequeña en el centro) |
| ⌃⌥↓ | Restore: vuelve al tamaño que tenía | | |

El quinto, ⌃⌥Espacio, abre el panel: todas las posiciones del menú flotando en mitad de la pantalla, cada una con una tecla debajo. Se pulsa esa tecla, o se hace clic, y la ventana va ahí. Las teclas están en el teclado como los dibujos en el panel (1 2 3 4, Q W E R, A S D F); también valen las flechas y Intro, y Esc o un clic en cualquier otro sitio lo cierra.

Todos los atajos se cambian en Ajustes, cualquier posición puede tener el suyo y la repetición se puede desactivar.

### Más posiciones

El menú y el panel empiezan con doce posiciones. Ajustes → Positions enseña arriba lo que hay en el menú y, debajo, todo lo que se puede añadir: dos tercios, cuartos, tres cuartos, mitades de arriba y abajo, esquinas, sextos y Fill. Con un clic, o arrastrándola hacia arriba, entra en el menú; al seleccionarla ahí se le da atajo, se mueve o se quita. Y si la que se busca no está, se dibuja: se arrastra sobre una pantalla en miniatura y ahí irá la ventana.

## El menú

El icono de la barra abre una rejilla con un dibujo por comando. Al pasar el puntero, la línea de arriba dice el nombre y el atajo; un clic coloca la ventana que esté delante. Mientras no se señala nada, esa línea dice de qué app es la ventana que se va a mover. Debajo, «Edit Positions…» abre los ajustes donde se cambia el menú, y después van los workspaces guardados y «Save Workspace…».

## Workspaces

Un workspace es una lista de apps, cada una con su sitio: WhatsApp en el primer tercio y Slack en los otros dos, por ejemplo.

- **Guardar:** se colocan las ventanas como se quieran y se elige «Save Workspace…» en el menú, o «Save Current Windows as a Workspace» en Ajustes. Tyler guarda una ventana por app de las que se ven en esa pantalla; las que están tapadas por otras se quedan fuera. Si una ventana coincide con una posición (un tercio, una mitad), la guarda como esa posición; si no, la guarda tal cual está («As Saved»).
- **Aplicar:** con su atajo (el primero recibe ⌃⌥1, el segundo ⌃⌥2…), desde el menú o con Apply en Ajustes. Cada app va a su sitio en la pantalla que se esté usando; las que están cerradas se abren y se colocan en cuanto tienen ventana. La primera app de la lista queda delante.
- **Editar:** en Ajustes → Workspaces se cambia el nombre, el atajo y la posición de cada app, se quitan apps o se añade cualquiera de las que estén abiertas.

Límites: mueve una ventana por app (la principal); una ventana a pantalla completa se deja como está; y si la ventana de una app está en otro escritorio de Mission Control, macOS cambia a ese escritorio en vez de traerla, porque no hay forma pública de mover ventanas entre escritorios.

## Ajustes

Se abren desde el menú (⌘,) o abriendo Tyler otra vez cuando ya está en marcha. Tienen tres pestañas:

- **Positions:** arriba lo que hay en el menú y abajo lo que se puede añadir. Se selecciona una posición del menú para cambiarle el atajo: clic en el atajo y se pulsan las teclas nuevas; Delete lo quita y Esc cancela. Un atajo solo vale para un comando o un workspace: dárselo a otro se lo quita al primero. Si otra app ya lo tiene, la fila lo avisa. Solo las posiciones que están en el menú tienen atajo en uso.
- **Workspaces:** los grupos guardados.
- **General:** el hueco entre ventanas y alrededor de la pantalla (0 a 24 pt), cuánto ocupa Expand (70 a 100 %), cuánto ocupa Center (40 a 80 %), el atajo que muestra el panel, si repetir un atajo cambia el tamaño, Launch at login y el botón que devuelve el menú, los atajos y los tamaños a los de fábrica (los workspaces y las posiciones dibujadas no se tocan).

Los valores se guardan en las preferencias de la app (`defaults read com.pdepablo.tyler`).

## Cuánto ocupa

Medido en la versión de este repositorio, en un Mac con Apple silicon y macOS 27:

| | |
| --- | --- |
| La app en disco | 1,0 MB |
| La descarga | 0,7 MB |
| Memoria mientras espera en la barra de menús | 14 MB |
| Procesador y energía mientras espera | 0 |

No hace nada hasta que se pulsa un atajo: sin temporizadores, sin consultas periódicas y sin procesos auxiliares. La ventana de ajustes es la única parte pesada (SwiftUI); se carga solo al abrirla y ocupa unos 30 MB que siguen en uso hasta que se cierra Tyler.

## Instalar

Hace falta un Mac con Apple silicon y macOS 13 o posterior. Solo se ha usado en macOS 27.

1. Descargar `Tyler.zip` de la [última versión](https://github.com/pdepablocom/tyler/releases/latest), abrirlo y mover Tyler a la carpeta Aplicaciones.
2. Abrirla. La primera vez macOS se negará, porque Tyler no está firmada con una cuenta de desarrollador de Apple. En Ajustes del Sistema → Privacidad y seguridad, bajar hasta la línea que habla de Tyler y pulsar «Abrir igualmente».
3. Activar Tyler en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Sin ese permiso no puede mover ventanas.

Su icono aparece en la barra de menús: una pieza alta con dos más pequeñas al lado.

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
- `settings` abre la ventana de ajustes y `panel` abre o cierra el panel.
- `workspaces` lista los workspaces guardados, `capture` dice qué ventanas guardaría ahora mismo (sin guardar nada) y `apply <nombre>` aplica uno.
- El id de un comando (`first-third`, `left-half`, `last-three-fourths`, `top-right`, `restore`… cualquier posición de la biblioteca, esté o no en el menú) mueve la ventana que esté delante y devuelve de dónde a dónde.

Para revisar la interfaz sin abrirla, `Tyler --render-ui <carpeta>` dibuja la rejilla del menú, el panel, las tres pestañas de ajustes y la hoja de dibujo en PNG.

## Icono

Una pieza alta a la izquierda y dos a la derecha, desiguales, un poco giradas y con esquinas de squircle. En el icono de la app las tres son láminas de cristal blanco, cada una a su altura sobre la placa: el canto recoge la luz arriba a la izquierda y la suelta abajo a la derecha, y debajo proyecta su sombra y un poco de luz. Todo en grises, sin color. macOS añade encima el brillo del contorno. La barra de menús usa el mismo dibujo en plano. Todo sale de `Sources/Icon.swift`; los valores del cristal están en `Icon.Glass`.

## Código

| Archivo | Qué hace |
| --- | --- |
| `Sources/Layout.swift` | La biblioteca de posiciones, sus atajos de fábrica, los ciclos al repetir un atajo y la geometría |
| `Sources/Settings.swift` | Lo que se guarda: el menú, los atajos, las posiciones dibujadas, hueco, tamaños y workspaces |
| `Sources/WindowMover.swift` | Lee y mueve ventanas con la API de Accesibilidad; guarda y aplica workspaces |
| `Sources/HotKeys.swift` | Atajos globales |
| `Sources/Picker.swift` | La rejilla de posiciones, pequeña en el menú y grande con teclas en el panel, y el dibujo de cada posición |
| `Sources/Panel.swift` | El panel flotante que abre ⌃⌥Espacio |
| `Sources/SettingsWindow.swift` | La ventana de ajustes y la hoja para dibujar una posición (SwiftUI, solo se carga al abrirla) |
| `Sources/AppDelegate.swift` | El menú de la barra y el arranque |
| `Sources/Icon.swift` | El icono de la barra de menús y el del `.app` |
| `Sources/Remote.swift` | Las órdenes que llegan desde la terminal |
| `Sources/SelfTest.swift` | Comprobaciones de geometría |
| `Sources/main.swift` | Decide entre abrir la app, pasar una orden desde la terminal o las herramientas de compilación |

Para añadir una posición basta una línea en `Commands.library` de `Layout.swift`: aparece en la biblioteca, en los workspaces y en la terminal. `Commands.defaults` es lo que trae el menú al empezar y `Commands.rings`, lo que recorre un atajo repetido.
