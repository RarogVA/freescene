# FreeScene

**Фильмы и сериалы на macOS, Android и Android TV.** Ищите сразу в нескольких
источниках, сравнивайте качество и озвучку, смотрите во встроенном плеере
или скачивайте видео. На Mac есть и отдельный каталог игр.

**[Скачать FreeScene](#установка)** · [Что нового](https://github.com/RarogVA/freescene/releases/latest) · [Сообщить о проблеме](https://github.com/RarogVA/freescene/issues)

## Скриншоты

**Листайте вправо →** Проведите по ленте влево или прокрутите колесо мыши
с зажатой клавишей Shift. Нажмите на снимок, чтобы увеличить его.

<!-- Внешняя таблица прокручивается на GitHub, внутренняя сохраняет пропорции снимков. -->
<table><tr><td>
  <table><tr>
    <td align="center">
      <img src="docs/screenshots/android-catalog.webp" height="320" alt="Каталог фильмов и сериалов на телефоне с Android">
      <br><b>Android</b> · Каталог
    </td>
    <td align="center">
      <img src="docs/screenshots/macos-catalog.webp" height="320" alt="Каталог на macOS со свёрнутым меню и выделенным сериалом «Праздники»">
      <br><b>macOS</b> · Каталог
    </td>
    <td align="center">
      <img src="docs/screenshots/tv-catalog.webp" height="320" alt="Два полных ряда постеров в каталоге Android TV">
      <br><b>Android TV</b> · Каталог
    </td>
    <td align="center">
      <img src="docs/screenshots/android-sources.webp" height="320" alt="Кнопки просмотра и скачивания в карточке сериала на Android">
      <br><b>Android</b> · 1080p
    </td>
    <td align="center">
      <img src="docs/screenshots/macos-sources.webp" height="320" alt="Варианты просмотра сериала «Праздники» на macOS с озвучкой и доступностью раздач">
      <br><b>macOS</b> · Просмотр и скачивание
    </td>
    <td align="center">
      <img src="docs/screenshots/tv-sources.webp" height="320" alt="На Android TV выделен источник 1080p с русской озвучкой">
      <br><b>Android TV</b> · Выбор качества с пульта
    </td>
    <td align="center">
      <img src="docs/screenshots/android-light.webp" height="320" alt="Боковое меню на телефоне с Android в светлой теме">
      <br><b>Android</b> · Меню
    </td>
    <td align="center">
      <img src="docs/screenshots/macos-light.webp" height="320" alt="Светлая тема на macOS с раскрытым меню и фильтром «Фильмы»">
      <br><b>macOS</b> · Светлая тема и фильтр «Фильмы»
    </td>
    <td align="center">
      <img src="docs/screenshots/tv-light.webp" height="320" alt="Светлая тема каталога на Android TV с меню слева">
      <br><b>Android TV</b> · Светлая тема
    </td>
  </tr></table>
</td></tr></table>

## Установка

Выберите сборку для своего устройства. Для Android с 32-битной системой
нужен APK **ARM 32** (`armeabi-v7a`), даже если сам процессор поддерживает 64 бита.

| Устройство | Скачать последнюю версию |
| --- | --- |
| Mac | [Apple Silicon](https://github.com/RarogVA/freescene/releases/latest/download/FreeScene-macos-arm64.dmg) · [Intel](https://github.com/RarogVA/freescene/releases/latest/download/FreeScene-macos-x86_64.dmg) |
| Телефон или планшет Android | [ARM64](https://github.com/RarogVA/freescene/releases/latest/download/app-arm64-v8a-mobile-release.apk) · [ARM 32](https://github.com/RarogVA/freescene/releases/latest/download/app-armeabi-v7a-mobile-release.apk) |
| Android TV или Google TV | [ARM64](https://github.com/RarogVA/freescene/releases/latest/download/app-arm64-v8a-tv-release.apk) · [ARM 32](https://github.com/RarogVA/freescene/releases/latest/download/app-armeabi-v7a-tv-release.apk) |

[Контрольные суммы SHA-256](https://github.com/RarogVA/freescene/releases/latest/download/SHA256SUMS.txt) · [Все выпуски](https://github.com/RarogVA/freescene/releases)

**На Mac** откройте DMG и перенесите FreeScene в «Программы». Если macOS
блокирует запуск, откройте в образе файл «Исправить запуск.md».

**На Android** установите APK для телефона или телевизора. При обновлении
вручную выбирайте тот же тип приложения и ту же архитектуру.

Для обновления из приложения откройте «О приложении» → «Проверить обновления».
На телевизоре нажмите **FreeScene** внизу левого меню под «Настройками».
Токен GitHub для обновления не требуется.

## Как пользоваться

- **Каталог.** «Фильмы» и «Сериалы» в левом меню фильтруют общий список.
  Повторное нажатие снимает фильтр. «Домой» очищает поиск и фильтры
  и возвращает к началу списка. В разделе «Новые» у каждой карточки есть
  видео, официальный тизер или трейлер.
- **Источники.** В настройках можно по отдельности включить Zona, NNM,
  RuTube, KinoPub, RHS и VK Видео. В карточке выберите провайдера,
  сравните озвучку, разрешение, размер файла и доступность раздачи.
  Прочерк означает, что качество неизвестно. Если в названии раздачи есть
  признаки экранной копии, в левом нижнем углу постера появится предупреждение.
- **VK Видео.** Поиск работает и без аккаунта. FreeScene открывает видео
  в своём плеере. Встроенная в сам ролик реклама может оставаться.
- **Просмотр.** В плеере можно переключать дорожки и субтитры, менять
  масштаб и перематывать видео, если источник это поддерживает.
  «Продолжить» на главной и в карточке возвращает к сохранённой позиции.
  Крестик на главной скрывает блок и сохраняет запись в истории.
- **Библиотека.** Добавляйте фильмы и сериалы в избранное или очередь.
  [История просмотра](docs/watch-history.md) сохраняет запись через три
  секунды и группирует записи по датам. Через минуту воспроизведения
  появляется отметка «Просмотрено». Паузы и перемотка не учитываются.
  Удаление записи из истории очищает связанный с ней сетевой кеш торрента.
- **Загрузки.** Торрент-видео можно смотреть во время загрузки. Плеер
  также открывает локальные видеофайлы. На macOS в разделе «Игры» доступен
  каталог AppsTorrent.
- **Оформление.** Выберите светлую или тёмную тему, цвет акцента
  и язык интерфейса — русский или английский.

### Управление на разных устройствах

**macOS.** Наведите указатель на строку источника. На месте качества
появятся кнопки просмотра и скачивания. Нажатие на саму строку запускает
просмотр, а значок глаза меняет отметку «Просмотрено».

**Android.** Откройте меню кнопкой слева вверху. В карточке нажмите на
обозначение качества, чтобы увидеть кнопки просмотра и скачивания.

**Android TV.** Выделите строку пультом. Разрешение видео появится под
названием, а на месте качества останется кнопка воспроизведения. Нажмите
**ОК**, чтобы начать просмотр. На шкале времени одно нажатие перематывает
на 10 секунд, удержание увеличивает шаг от одной до пяти минут.
«Назад» ставит видео на паузу, повторное нажатие закрывает плеер.

## Исходный код и сборка

В открытом репозитории находятся интерфейс, движок, плееры и контракт
провайдеров. Проект собирается с демонстрационным каталогом. В официальных
сборках приватные реализации провайдеров работают внутри приложения.
Отдельный сервер FreeScene не нужен. Доступность видео зависит от источника
и региона.

Для проверки проекта нужны Flutter 3.47.7 и Dart 3.13.5.

```sh
flutter pub get
flutter analyze
flutter test
```

Для Android установите JDK 17 и Android SDK/NDK. Выполните команду для нужной платформы.

```sh
python3 tools/build_android.py --flavor mobile --preview
python3 tools/build_android.py --flavor tv --preview
```

Для macOS нужны Xcode, CMake, Boost и VLC 3.0.21.
Для Intel добавьте к команде `--arch x86_64 --vlc /path/to/intel/VLC.app`.

```sh
python3 tools/build_freescene.py --destination build/preview --channel preview
```

Подробнее о [контракте провайдеров](docs/provider-api.md),
[сборке Android](docs/android.md) и [подписи приложения](docs/signing.md).

Исходный код распространяется по [лицензии MIT](LICENSE). У сторонних компонентов
собственные лицензии. См. [зависимости](docs/licensing.md),
[libVLC](docs/vlc-distribution.md) и [Android audio](docs/android-audio.md).
Архивы исходников распространяемых компонентов VLC и Android audio прилагаются
к официальным выпускам.
