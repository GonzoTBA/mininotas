# MiniNotas

**Un Obsidian ligero y geek para macOS.**

MiniNotas es una aplicación nativa y deliberadamente pequeña para trabajar con una bóveda de notas Markdown sin cargar con una plataforma completa de plugins, servicios y funciones que quizá no necesitas.

Abre directamente una bóveda de Obsidian existente: tus notas siguen siendo archivos `.md` normales, legibles y tuyos. No hay importaciones, bases de datos propietarias ni sincronización obligatoria.

## Qué ofrece

- Interfaz nativa para macOS creada con SwiftUI y AppKit.
- Tres columnas: búsqueda, notas con solapas y calendario.
- Apertura directa de bóvedas de Obsidian.
- Renderizado y edición *live* de Markdown.
- Edición modal inspirada en Vim, con movimientos, cantidades, `dd`, `r`, `o`, `O` y paginación.
- Búsqueda rápida de notas y navegación por teclado.
- Notas diarias desde el calendario.
- Solapas persistentes entre sesiones.
- Creación rápida de notas con `⌘T` y renombrado inmediato del título provisional.
- Cierre de solapas con `⌘W` y navegación con `⌘1`…`⌘9`.
- Copia de fragmentos seleccionados con `⌘C`.
- Eliminación segura desde resultados o solapas, con confirmación y traslado a la Papelera.
- Compatibilidad con notas cifradas `.mdenc` de Meld Encrypt 2.x: apertura, edición y guardado sin descifrar nunca el archivo en disco.
- Cifrado explícito de una nota mediante el menú contextual: **Cifrar y reemplazar…**.
- Tamaño de letra e interlineado configurables.
- Adaptación a la apariencia clara y oscura.
- Interfaz localizada en español, alemán e inglés.

## Filosofía

MiniNotas no pretende reemplazar cada rincón de Obsidian. Pretende conservar la parte esencial: abrir una carpeta, encontrar una nota, leerla, editarla y enlazar ideas sin que la herramienta se interponga.

Es una aplicación para quien disfruta de Markdown, los atajos de teclado, Vim y el software que hace pocas cosas con intención.

## Requisitos

- macOS 15 o posterior.
- Xcode con las herramientas de línea de comandos y Swift 6.

## Compilar

```bash
git clone https://github.com/GonzoTBA/mininotas.git
cd mininotas
swift test
./scripts/build-app.sh
```

La aplicación se genera en `dist/MiniNotas.app`. Para que Spotlight la encuentre, cópiala a `/Applications`:

```bash
ditto dist/MiniNotas.app /Applications/MiniNotas.app
open /Applications/MiniNotas.app
```

## Privacidad y formato de datos

MiniNotas trabaja directamente sobre los archivos Markdown de la bóveda seleccionada. Antes de probar software en desarrollo con notas importantes, es recomendable mantener una copia de seguridad de la bóveda.

### Notas cifradas compatibles con Meld Encrypt

MiniNotas reconoce archivos `.mdenc` creados por el plugin [Meld Encrypt](https://github.com/meld-cp/obsidian-encrypt) 2.x, incluido el formato usado por la versión 2.4.5. Las notas se descifran sólo en memoria al abrirlas y se vuelven a cifrar al guardar; la contraseña no se almacena en la bóveda ni en las preferencias de MiniNotas y se descarta al cerrar la pestaña.

El formato compatible usa AES-256-GCM y una clave derivada con PBKDF2-HMAC-SHA-512 (210.000 iteraciones), con salt e IV aleatorios por archivo. Para cifrar una nota normal, usa **Cifrar y reemplazar…** desde su menú contextual: sustituye el `.md` original por un `.mdenc` tras solicitar la contraseña dos veces.

El cifrado protege los archivos, pero una contraseña olvidada no puede recuperarse. Conserva copias de seguridad y prueba primero el flujo con una nota no sensible, especialmente antes de convertir material importante.

## Créditos

- Concepto, dirección de producto y pruebas: **Javier ([@GonzoTBA](https://github.com/GonzoTBA))**.
- Diseño técnico e implementación colaborativa: **OpenAI Codex**.

MiniNotas nació como una conversación iterativa: una necesidad personal convertida paso a paso en una herramienta nativa.

## Licencia

[MIT](LICENSE). Puedes usar, estudiar, modificar y distribuir MiniNotas libremente conforme a sus términos.
