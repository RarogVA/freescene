import 'package:flutter/material.dart';

/// Published in-app release notes, newest first.
const currentReleaseVersion = '2.1.0';

Map<String, List<(IconData, String)>> releaseNotes({
  required bool english,
  required bool tv,
  required bool mobile,
}) => {
  currentReleaseVersion: [
    (
      Icons.play_circle_outline,
      english
          ? 'The orange new-episode mark on a title page is now a button. It opens the release that contains the new episode or film.'
          : 'Оранжевый значок новой серии в карточке теперь кнопка. Он открывает раздачу, в которой есть новая серия или фильм.',
    ),
    (
      Icons.sort_rounded,
      english
          ? 'New releases stay at the top of the source list. Filters still apply, and matching new releases remain on top.'
          : 'Новые раздачи закреплены вверху списка источников. Фильтры продолжают работать, а подходящие под них новинки остаются сверху.',
    ),
    (
      Icons.check_circle_outline,
      english
          ? 'The mark clears after a successful launch, not just from opening the card. With several new items it stays until all of them are opened.'
          : 'Отметка снимается после успешного запуска, а не от открытия карточки. Если новинок несколько, она держится, пока не открыты все.',
    ),
    if (tv)
      (
        Icons.tv_rounded,
        english
            ? 'On Android TV the update action is a separate focus stop. Arrow keys and Back return to the expected row.'
            : 'На Android TV кнопка обновления — отдельная фокус-остановка. Стрелки и «Назад» возвращают к ожидаемой строке.',
      ),
  ],
  '2.0.9': [
    (
      Icons.search_rounded,
      english
          ? 'Short searches show matching titles sooner. More results load as you scroll.'
          : 'Короткие запросы быстрее показывают первые карточки. Остальные результаты подгружаются при прокрутке.',
    ),
    (
      Icons.history_rounded,
      english
          ? 'After an update, you can read the changes from every version you skipped.'
          : 'После обновления можно прочитать изменения во всех пропущенных версиях.',
    ),
    if (tv)
      (
        Icons.system_update_alt,
        english
            ? 'Update and download status stays visible beneath the progress bar on Android TV.'
            : 'На Android TV статус обновления и загрузки остаётся виден под индикатором.',
      ),
  ],
  '2.0.8': [
    (
      Icons.search_rounded,
      english
          ? 'The first matching titles appear as soon as a catalogue responds. Other results join them as they arrive.'
          : 'Первые карточки появляются, как только ответит один из каталогов. Остальные результаты добавляются по мере загрузки.',
    ),
    if (!tv && !mobile)
      (
        Icons.sports_esports_outlined,
        english ? 'Hiding Games in Settings also excludes games from search.' : 'Если скрыть игры в настройках, поиск будет искать только фильмы и сериалы.',
      ),
    if (!tv && !mobile)
      (
        Icons.keyboard_return_rounded,
        english
            ? 'Search starts sooner after typing. Pressing Enter keeps results that have already arrived for the same query.'
            : 'Поиск начинается быстрее после ввода. Нажатие Enter сохраняет уже найденные карточки для того же запроса.',
      ),
  ],
  '2.0.7': [
    (
      Icons.search_rounded,
      english
          ? (mobile || tv
                ? 'One search now finds films and series together.'
                : 'One search now finds films, series and games together.')
          : (mobile || tv
                ? 'Один запрос теперь находит фильмы и сериалы вместе.'
                : 'Один запрос теперь находит фильмы, сериалы и игры вместе.'),
    ),
    (
      Icons.sell_outlined,
      english
          ? 'Cards show the year on the left and a colour-coded title type on the right.'
          : 'На карточках слева показан год, а справа — тип с цветной меткой.',
    ),
    if (!tv && !mobile)
      (
        Icons.tune_rounded,
        english
            ? 'Appearance settings use purple switches. In Downloads, a rounded highlight follows the selected limit and keyboard focus.'
            : 'В разделе «Интерфейс» у переключателей фиолетовый акцент. В «Загрузках» у выбранного лимита и фокуса клавиатуры одинаковое скругление.',
      ),
  ],
  '2.0.6': [
    if (!tv && !mobile) ...[
      (
        Icons.videogame_asset_outlined,
        english
            ? 'Game titles keep their original spelling in the Russian interface. To show only Movies and Series on Home, turn on Hide Games button in Settings → Appearance.'
            : 'В русском интерфейсе названия игр показываются в оригинале. Чтобы на главной остались только «Фильмы» и «Сериалы», включите «Скрывать кнопку игр» в настройках интерфейса.',
      ),
      (
        Icons.info_outline,
        english
            ? 'Open About from the round button at the top right of Settings. Request permissions again is now under Notifications.'
            : 'Кнопка «О приложении...» теперь в правом верхнем углу настроек. Повторно запросить разрешения можно внизу блока «Уведомления».',
      ),
    ] else
      (
        Icons.desktop_mac_outlined,
        english
            ? 'This release updates the game catalog and Settings on macOS.'
            : 'В этой версии обновлены каталог игр и настройки FreeScene для macOS.',
      ),
  ],
  '2.0.5': [
    (
      Icons.add_rounded,
      english
          ? 'An orange plus in Favorites and Queue marks a film, season or episode newly available on trackers. It clears in both lists when the new source appears on the title page.'
          : 'Оранжевый плюс в «Избранном» и «Очереди» означает, что на трекерах появился фильм, сезон или серия. Плюс исчезнет в обоих списках, когда новая раздача появится в открытой карточке.',
    ),
    (
      Icons.search_rounded,
      english
          ? 'Search filters out sources dated before the premiere, so an older series with the same name is easier to distinguish.'
          : 'Поиск отсеивает источники с датой раньше премьеры. Так серии старого одноимённого сериала не попадут в карточку нового.',
    ),
    (
      Icons.check_rounded,
      english
          ? 'You can clear a manual Watched mark from the tile menu. Individual sources keep their own watched status.'
          : 'Ручную отметку «Просмотрено» можно снять через меню плитки. У отдельных источников сохраняются свои отметки.',
    ),
    if (!tv && !mobile)
      (
        Icons.videogame_asset_outlined,
        english
            ? 'Games appears on the home screen when at least one game provider is enabled.'
            : 'Раздел «Игры» появляется на главной, когда включён хотя бы один игровой провайдер.',
      ),
    if (!tv && !mobile)
      (
        Icons.video_library_outlined,
        english
            ? 'The Dock lists the player as a separate window. Select it to return to the video where you left off.'
            : 'Плеер появился в списке окон FreeScene в Dock. Выберите его, чтобы вернуться к открытому видео.',
      ),
  ],
  '2.0.4': [
    (
      Icons.audiotrack_outlined,
      english
          ? 'With English selected in FreeScene, the player prefers English audio, then a track marked as original. You can still choose another track.'
          : 'Если в FreeScene выбран английский язык, плеер предпочитает английскую дорожку, а затем оригинальную. Дорожку можно сменить вручную.',
    ),
    (
      Icons.translate_rounded,
      english
          ? 'Player controls, menus and torrent status follow the app language. Title pages show English genres and descriptions when available.'
          : 'Кнопки и меню плеера, а также статус торрента учитывают язык приложения. В английском режиме карточки показывают жанры и доступные описания на английском.',
    ),
    if (!tv && !mobile)
      (
        Icons.movie_outlined,
        english
            ? 'Title pages and search results now follow the TV layout. Hover over a result to watch or download. Season and episode filters appear below the result count.'
            : 'Карточки и список найденного оформлены в стиле ТВ. Наведите курсор на результат, чтобы посмотреть или скачать. Фильтры сезона и серии находятся под счётчиком результатов.',
      ),
    if (!tv && !mobile)
      (
        Icons.favorite_outline,
        english
            ? 'Posters show watched, favorite and queue status. Right-click or press and hold to manage these from the tile menu.'
            : 'На постерах видны отметки просмотра, избранного и очереди. Для действий с плиткой откройте меню правым кликом или долгим нажатием.',
      ),
    if (tv)
      (
        Icons.live_tv_outlined,
        english
            ? 'The Play button appears when a search result receives focus. Pressing and holding a tile shows the hold animation again.'
            : 'Кнопка воспроизведения появляется при фокусе на результате поиска. При удержании плитки снова видна анимация.',
      ),
    (
      Icons.delete_outline_rounded,
      english
          ? 'The dialogs for deleting history entries and downloads now use matching buttons. Cancel receives focus first.'
          : 'Окна удаления записей истории и загрузок получили единые кнопки. При открытии выбрана «Отмена».',
    ),
  ],
  '2.0.3': [
    (
      Icons.info_outline,
      english ? 'Updated the About screen.' : 'Обновлено окно «О приложении».',
    ),
    if (!tv && !mobile)
      (
        Icons.mic,
        english
            ? 'Voice search now explains when macOS Dictation is disabled or speech recognition files are missing, and offers a shortcut to settings.'
            : 'Голосовой поиск объясняет, когда в macOS отключена Диктовка или отсутствуют файлы распознавания, и предлагает перейти к настройкам.',
      ),
    if (tv)
      (
        Icons.sync_rounded,
        english
            ? 'Update and license buttons now have icons matching the desktop app.'
            : 'Кнопки обновлений и лицензий получили значки в стиле десктопного приложения.',
      ),
  ],
  '2.0.2': [
    (
      Icons.favorite_rounded,
      english
          ? 'Saved favorites, queue items and selected source providers now use the purple focus accent. Provider filters no longer have checkboxes.'
          : 'Избранное, очередь и выбранные провайдеры выделены фиолетовым акцентом фокуса. У фильтров провайдеров убраны галочки.',
    ),
    if (!tv)
      (
        Icons.swipe,
        english
            ? 'Swipe left or right in the catalogue to switch between Films, Series and Games where available.'
            : 'Свайпайте влево и вправо в каталоге для перехода между фильмами, сериалами и играми, если они доступны.',
      ),
    if (mobile)
      (
        Icons.search,
        english
            ? 'Compact search opens over the section switch, with voice search, filters and refresh in one pill.'
            : 'Компактный поиск раскрывается поверх переключателя разделов. Голосовой поиск, фильтры и обновление находятся внутри.',
      ),
    if (!tv && !mobile) ...[
      (
        Icons.mic,
        english
            ? 'Voice search on macOS and fixed icon actions inside search. Poster hover and context menus match TV.'
            : 'Голосовой поиск на macOS и компактные кнопки внутри поиска. Наведение на постеры и контекстное меню приведены к стилю ТВ.',
      ),
      (
        Icons.tune,
        english
            ? 'Back buttons keep page titles in place. Downloads, About and animation settings now use the shared controls style.'
            : 'Кнопка «Назад» больше не сдвигает заголовки. Обновлён стиль кнопок загрузок, «О приложении» и переключателя анимаций.',
      ),
    ],
    if (tv)
      (
        Icons.history,
        english
            ? 'Hold a history entry to open its title or watch. In source results, the first Back press returns focus to the start of the list.'
            : 'Удерживайте запись истории, чтобы перейти к карточке или смотреть. В найденных источниках первое нажатие «Назад» возвращает фокус к началу списка.',
      ),
  ],
  '2.0.1': [
    (
      Icons.filter_alt_outlined,
      english
          ? 'Filter fields no longer overlap. The country picker now includes “Exclude Russia” on phones and desktop.'
          : 'Поля фильтра больше не накладываются друг на друга. «Не Россия» теперь доступна на телефонах и компьютерах.',
    ),
    if (!tv && !mobile) ...[
      (
        Icons.touch_app_outlined,
        english
            ? 'Hold a poster, use a secondary click or Force Click on the trackpad to open its action menu.'
            : 'Удерживайте постер или используйте вторичный клик либо Force Click трекпада, чтобы открыть меню действий.',
      ),
      (
        Icons.motion_photos_on_outlined,
        english
            ? 'A TV-style catalogue header and rounded controls with animated labels, search, season and episode filters. Turn animations off in Settings.'
            : 'Шапка каталога в стиле ТВ и круглые кнопки с раскрытием подписей. Обновлены поиск, сезоны, серии и список найденного. Анимации можно отключить в настройках.',
      ),
    ],
  ],
  '2.0.0': [
    (
      Icons.palette_outlined,
      english
          ? 'New light and dark themes, rounded posters and an F icon that follows your theme.'
          : 'Светлая и тёмная темы, скруглённые постеры и знак F, который меняет цвета вместе с темой.',
    ),
    if (tv)
      (
        Icons.settings_remote_outlined,
        english
            ? 'Press OK to open a title. Hold OK to watch, save to favorites or add to your queue.'
            : 'Нажмите ОК, чтобы открыть карточку. Удерживайте ОК, чтобы начать просмотр, добавить в избранное или в очередь.',
      )
    else if (mobile)
      (
        Icons.touch_app_outlined,
        english
            ? 'Tap a poster to open it. Hold it to see actions. Your lists are in the bottom navigation.'
            : 'Касание постера открывает карточку, удержание — меню действий. Избранное и очередь доступны в «Списках» на нижней панели.',
      )
    else
      (
        Icons.mouse_outlined,
        english
            ? 'Hover over a poster to add a title to favorites or your queue.'
            : 'Наведите указатель на постер, чтобы добавить фильм в избранное или в очередь.',
      ),
    (
      Icons.motion_photos_on_outlined,
      english
          ? 'You can turn interface animations off in Settings.'
          : 'Анимации интерфейса можно отключить в настройках.',
    ),
  ],
};
