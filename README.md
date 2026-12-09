![MacPaint in English: drawing tools, canvas, and layers](docs/images/macpaint-en.png)

# MacPaint

[English](#english) · [Русский](#русский)

## English

A native raster image editor for **macOS 14+ and Apple Silicon (M1 and later)**, with a familiar Windows 11 Paint-style ribbon. English and Russian interfaces, brushes, shapes, text, and full layer support.

I got tired of not having a "simple" Paint app for Mac (or maybe I just haven't found one yet =).

Built with Swift and AppKit. Runs locally, without Electron or third-party packages.

### Interface language

On first launch, MacPaint selects English or Russian from your macOS preferred language list. If neither language is in that list, it uses English.

To switch, choose **View → Language** / **Вид → Язык** → **English** or **Русский**. The interface updates immediately, and your manual choice is saved for future launches. **System Default** / **Как в системе** restores automatic selection. Switching languages preserves your image, selection, and undo history.

### Features

- Pencil, eraser, color picker, fill with tolerance, magnifier, and move tools; nine brushes, adjustable size and opacity, and graphics tablet pressure support.
- 24 shapes with outlines and fills; hold Shift for straight lines, circles, and squares. Click to add polygon vertices and double-click to finish. For a curve, draw a line, then drag to bend it.
- Text with system fonts, size, bold, italic, underline, alignment, and transparent or opaque backgrounds.
- Rectangular and free-form selections, moving, resizing with handles, transparent selection using Color 2, and copying and pasting images through the clipboard.
- Layers with visibility, opacity, ordering, renaming, duplication, merging, and deletion. Import images as separate layers or drag files onto the canvas.
- Cropping, image and canvas resizing, 90°/180° and custom rotation, flipping, skewing, color inversion, and grayscale.
- Background removal using Apple Vision, processed locally on your Mac. Results depend on how clearly the subject stands out in the photo.
- Undo/redo, unsaved-change prompts, and recovery after an unexpected shutdown.
- Open image formats supported by macOS; export PNG, JPEG, TIFF, BMP, GIF, and HEIC. PNG/TIFF preserve transparency; JPEG/BMP/HEIC use a white background. GIF export produces a single frame.
- Editable `.macpaint` projects preserve all layers, their visibility, order, and opacity. Printing and PDF output through the system print dialog.
- Zoom from 10–3200%, rulers, a pixel grid at 400% and above, light/dark/system themes, and full screen.

Legacy `.paintmac` projects from the first version can still be opened. New projects are saved as `.macpaint`.

This is an independent implementation. Cloud Copilot, Cocreator, generative fill/erase, and Microsoft's `.paint` format are not implemented. `.macpaint` is a custom format and is not compatible with `.paint`. This is not an official port of Microsoft Paint or a bit-for-bit reproduction of its behavior.

### Keyboard shortcuts

| Keys | Action |
| --- | --- |
| B / P / E / G / I / T | Brush / pencil / eraser / fill / color picker / text |
| M / L / V / U / Z | Selection / lasso / move / shapes / magnifier |
| X / D | Swap colors / black and white |
| [ / ] | Brush size |
| Option + click | Pick a color from the canvas |
| Right-click | Draw with Color 2; select Color 2 in the palette |
| Space + drag | Pan the canvas |
| ⌘ + scroll, pinch gesture | Zoom |
| ⌘0 / ⌘1 | Fit to window / 100% |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘C / ⌘X / ⌘V | Copy / cut / paste |
| ⌘A / ⌘D | Select all / deselect |
| Arrow keys / Shift + arrow keys | Move the selection by 1 / 10 pixels |
| Enter / Esc | Apply / cancel a selection move |
| ⌘Enter | Apply text |
| ⌘S / ⇧⌘S | Save project / save as |
| ⇧⌘E | Export a standard image |
| ⌘R / ⇧⌘R | Image size / canvas size |
| ⇧⌘N | New layer |

### Install with Homebrew

Requires macOS 14 or later and Apple Silicon. Add the project's tap, then install:

```sh
brew tap fbwest/macpaint https://github.com/fbwest/MacPaint.git
brew install --cask fbwest/macpaint/macpaint
```

This is a third-party tap maintained in this repository. Release builds currently use an ad-hoc signature and are not notarized by Apple; macOS may block the first launch. Homebrew installation does not remove that restriction.

To update when a new release is added to the tap:

```sh
brew update
brew upgrade --cask fbwest/macpaint/macpaint
```

### Build and run

Requires a Mac with Apple Silicon, macOS 14 or later, and Apple Command Line Tools with Swift 5.9+. A full Xcode installation is optional.

Clone the repository or download the source, then run these commands from the project root:

```sh
zsh Scripts/build.sh
open dist/MacPaint.app
```

The script builds an arm64 Release, generates the icons, signs the app with an ad-hoc signature, and creates a ZIP archive. Once you have the source, building does not require an internet connection.

Build outputs:

- `dist/MacPaint.app` — the application; you can move it to Applications.
- `dist/MacPaint-Apple-Silicon.zip` — the application archive.

Distribution with a developer signature requires a Developer ID and Apple notarization.

### Sample project

[Alpine.macpaint](Samples/Alpine.macpaint) is a four-layer sample landscape. Open it through **File → Open**. A [PNG preview](Samples/Alpine.png) is also available.

### Verification

Core checks run without a full Xcode or XCTest installation:

```sh
zsh Scripts/check.sh
```

Check the real application window, project saving, PNG export, undo/redo, clipboard operations, and zoom:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --smoke "$PWD/Verification/Smoke"
```

Visual checks cover 9 main-window states, the export accessory for 6 formats at 3 widths in 2 themes, and 7 modal dialogs:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --visual-checks "$PWD/Verification/Visual"
```

These checks require a macOS graphical session. Screenshots and reports are saved in the specified `Verification` directories. Verification runs use a separate recovery folder and do not save window dimensions to user preferences.

Measure live scrolling at 75%, 100%, and 400%, both during a paste and after applying it:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --scroll-checks "$PWD/Verification/Scroll" --scroll-image /path/to/image.png
```

Omit `--scroll-image` to use the sample artwork at 2400 × 1350. The report and per-frame CSV record display-link callback intervals and source image updates. These intervals measure window responsiveness, not GPU presentation timestamps. The canvas uses Core Animation image layers; scrolling and zooming preserve their original pixel contents.

Language checks cover automatic selection, menu switching without losing the document, selection, or pending text, and all visual checks in both English and Russian:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --localization-checks "$PWD/Verification/Localization"
```

Language checks use a separate preferences store. `Scripts/check.sh` also verifies that the language choice persists across separate processes.

### Repository layout

- `Sources/MacPaint` — the AppKit interface and application commands.
- `Sources/MacPaintCore` — raster operations, layers, and the project format.
- `Tests/MacPaintCoreTests` — executable core checks.
- `Resources` — application metadata and the original icon artwork.
- `Scripts` — building, icon generation, and verification scripts.
- `Samples` — the sample project and its export.
- `docs/images` — README screenshots.

### Limits

Up to 8192 pixels per side, 24 million pixels per canvas, 64 layers, and 64 million pixels across all layers. Undo history is limited to approximately 256 MB or 60 operations. A recovery copy is saved in the current user's Application Support directory.

### License

Licensed under the [MIT License](LICENSE). Copyright © 2026 fbwest.

---

## Русский

![Интерфейс MacPaint на русском: инструменты рисования, холст и слои](docs/images/macpaint.png)

Нативный растровый редактор для **macOS 14+ и Apple Silicon (M1 и новее)** со знакомой лентой инструментов Paint из Windows 11. Русский и английский интерфейс, кисти, фигуры, текст и полноценная работа со слоями.

Меня запарило, что нет "простого" paint для Mac (а может я его просто не нашёл =).

Написан на Swift и AppKit. Работает локально, без Electron и сторонних пакетов.

### Язык интерфейса

При первом запуске MacPaint выбирает русский или английский по списку предпочитаемых языков macOS. Если в этом списке нет поддерживаемого языка, используется английский.

Переключение: **Вид → Язык** / **View → Language** → **Русский** или **English**. Интерфейс обновляется сразу, а ручной выбор сохраняется при следующих запусках. Пункт **Как в системе** / **System Default** возвращает автоматический выбор. Рисунок, выделение и история отмены сохраняются при переключении.

### Возможности

- Карандаш, ластик, пипетка, заливка с допуском, лупа, перемещение; девять кистей, размер и непрозрачность, давление графического планшета.
- 24 фигуры, контур и заливка; Shift для прямых линий, кругов и квадратов. Многоугольник строится щелчками; двойной щелчок завершает его. Кривая: проведите линию, затем перетащите её изгиб.
- Текст: системные шрифты, размер, жирный, курсив, подчёркивание, выравнивание и прозрачный/цветной фон.
- Прямоугольное и произвольное выделение, перенос, масштабирование за маркеры, прозрачное выделение по цвету 2, копирование и вставка изображений из буфера обмена.
- Слои: видимость, непрозрачность, порядок, переименование, дублирование, объединение, удаление. Импорт изображения отдельным слоем и перетаскивание файлов на холст.
- Обрезка, изменение размера изображения или холста, повороты на 90°/180° и произвольный угол, отражение, наклон, инверсия и оттенки серого.
- Удаление фона через Apple Vision, локально на Mac. Результат зависит от того, насколько хорошо на фотографии различим объект.
- Отмена/повтор, предупреждение о несохранённых изменениях и резервное восстановление после аварийного завершения.
- Открытие форматов изображений, поддерживаемых macOS; экспорт PNG, JPEG, TIFF, BMP, GIF, HEIC. PNG/TIFF сохраняют прозрачность; JPEG/BMP/HEIC получают белую подложку. GIF экспортируется одним кадром.
- Редактируемые проекты `.macpaint` сохраняют все слои, их видимость, порядок и непрозрачность. Печать и PDF через системный диалог печати.
- Масштаб 10–3200%, линейки, пиксельная сетка от 400%, светлая/тёмная/системная тема, полный экран.

Старые проекты `.paintmac` первой версии продолжают открываться. Новые проекты сохраняются как `.macpaint`.

Это независимая реализация. Облачные Copilot, Cocreator, генеративная заливка/стирание и формат Microsoft `.paint` не реализованы. `.macpaint` — собственный формат, он не совместим с `.paint`. Это не официальный перенос Microsoft Paint и не полное побитовое воспроизведение его поведения.

### Основные сочетания

| Клавиши | Действие |
| --- | --- |
| B / P / E / G / I / T | Кисть / карандаш / ластик / заливка / пипетка / текст |
| M / L / V / U / Z | Выделение / лассо / перемещение / фигуры / лупа |
| X / D | Поменять цвета / чёрный и белый |
| [ / ] | Размер кисти |
| Option + щелчок | Взять цвет с холста |
| Правая кнопка мыши | Рисовать цветом 2; выбрать цвет 2 в палитре |
| Пробел + перетаскивание | Прокрутка холста |
| ⌘ + колесо, жест щипка | Масштаб |
| ⌘0 / ⌘1 | Вписать в окно / 100% |
| ⌘Z / ⇧⌘Z | Отменить / повторить |
| ⌘C / ⌘X / ⌘V | Копировать / вырезать / вставить |
| ⌘A / ⌘D | Выделить всё / снять выделение |
| Стрелки / Shift + стрелки | Сдвиг выделения на 1 / 10 пикселей |
| Enter / Esc | Применить / отменить перенос выделения |
| ⌘Enter | Применить текст |
| ⌘S / ⇧⌘S | Сохранить проект / сохранить как |
| ⇧⌘E | Экспорт обычного изображения |
| ⌘R / ⇧⌘R | Размер изображения / холста |
| ⇧⌘N | Новый слой |

### Установка через Homebrew

Нужны macOS 14 или новее и Apple Silicon. Подключите tap проекта и установите приложение:

```sh
brew tap fbwest/macpaint https://github.com/fbwest/MacPaint.git
brew install --cask fbwest/macpaint/macpaint
```

Это сторонний tap, который поддерживается в этом репозитории. Текущие релизные сборки имеют ad-hoc подпись и не нотариализированы Apple; macOS может заблокировать первый запуск. Установка через Homebrew не снимает это ограничение.

Обновление после добавления нового релиза в tap:

```sh
brew update
brew upgrade --cask fbwest/macpaint/macpaint
```

### Сборка и запуск

Нужны Mac с Apple Silicon, macOS 14 или новее и Apple Command Line Tools со Swift 5.9+. Полный Xcode не обязателен.

Клонируйте репозиторий или скачайте исходники, затем выполните в корне проекта:

```sh
zsh Scripts/build.sh
open dist/MacPaint.app
```

Скрипт собирает Release для arm64, создаёт иконки, подписывает приложение ad-hoc подписью и упаковывает ZIP. После загрузки исходников сборка не требует интернета.

Результат сборки:

- `dist/MacPaint.app` — приложение; его можно перенести в «Программы».
- `dist/MacPaint-Apple-Silicon.zip` — архив приложения.

Для распространения с подписью разработчика нужны Developer ID и нотариализация Apple.

### Пример проекта

[Alpine.macpaint](Samples/Alpine.macpaint) — рисунок с четырьмя слоями, показанный на скриншоте. Откройте его через меню «Файл» → «Открыть». [Версия PNG](Samples/Alpine.png) подходит для обычного просмотра.

### Проверки

Проверки ядра работают и без полного Xcode/XCTest:

```sh
zsh Scripts/check.sh
```

Проверка настоящего окна, сохранения проекта, экспорта PNG, отмены/повтора, буфера обмена и масштаба:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --smoke "$PWD/Verification/Smoke"
```

Визуальные проверки охватывают 9 состояний главного окна, строку экспорта для 6 форматов в 3 размерах и 2 темах, а также 7 модальных диалогов:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --visual-checks "$PWD/Verification/Visual"
```

Для этих проверок нужна графическая сессия macOS. Снимки и протокол сохраняются в указанных каталогах `Verification`. Проверочные запуски используют отдельную папку восстановления и не сохраняют размеры окна в пользовательские настройки.

Проверка прокрутки настоящего окна при 75%, 100% и 400%, во время вставки и после её применения:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --scroll-checks "$PWD/Verification/Scroll" --scroll-image /путь/к/изображению.png
```

Без `--scroll-image` используется пример размером 2400 × 1350. Протокол и CSV по кадрам содержат интервалы вызовов display link и число обновлений исходного изображения. Интервалы показывают отзывчивость окна, а не время фактического показа кадра GPU. Холст использует слои Core Animation: прокрутка и масштабирование сохраняют исходные пиксели в слоях.

Проверка языков: автоматический выбор, переключение через меню без потери документа, выделения и текста, а также все визуальные проверки на русском и английском:

```sh
dist/MacPaint.app/Contents/MacOS/MacPaint --localization-checks "$PWD/Verification/Localization"
```

Проверки языка используют отдельное хранилище настроек. Сохранение выбора между отдельными процессами дополнительно проверяет `Scripts/check.sh`.

### Структура репозитория

- `Sources/MacPaint` — интерфейс AppKit и команды приложения.
- `Sources/MacPaintCore` — растровые операции, слои и формат проекта.
- `Tests/MacPaintCoreTests` — исполняемые проверки ядра.
- `Resources` — настройки приложения и исходник иконки.
- `Scripts` — сборка, создание иконок и запуск проверок.
- `Samples` — пример проекта и его экспорт.
- `docs/images` — изображения для README.

### Ограничения

До 8192 пикселей по одной стороне, до 24 млн пикселей на холст, до 64 слоёв и 64 млн пикселей суммарно по слоям. История ограничена приблизительно 256 МБ или 60 операциями. Резервная копия для аварийного восстановления сохраняется в каталоге Application Support текущего пользователя.

### Лицензия

Проект распространяется под [лицензией MIT](LICENSE). Copyright © 2026 fbwest.
