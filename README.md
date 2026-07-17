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

## Créditos

- Concepto, dirección de producto y pruebas: **Javier ([@GonzoTBA](https://github.com/GonzoTBA))**.
- Diseño técnico e implementación colaborativa: **OpenAI Codex**.

MiniNotas nació como una conversación iterativa: una necesidad personal convertida paso a paso en una herramienta nativa.

## Licencia

[MIT](LICENSE). Puedes usar, estudiar, modificar y distribuir MiniNotas libremente conforme a sus términos.
