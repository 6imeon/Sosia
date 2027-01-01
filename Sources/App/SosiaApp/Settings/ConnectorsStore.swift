import WidgetFacts

extension ConnectorsModel {
  /// The window's choices, kept with the other doors in the settings.
  convenience init(
    store: SettingsStore, use: @escaping (Doors) -> Void = { _ in }, home: HomeForm = HomeForm(),
    newsSaved: @escaping () -> Void = {}, ways: Ways = Ways()
  ) {
    self.init(
      saved: { store.settings.doors.connectors },
      save: { choices in
        // Onto what is saved: Settings may have changed another door.
        var doors = store.settings.doors
        doors.connectors = choices
        store.settings.doors = doors
        use(doors)
      }, home: home,
      news: NewsForm(
        saved: { store.settings.news },
        save: { news in
          store.settings.news = news
          newsSaved()
        }), ways: ways)
  }
}
