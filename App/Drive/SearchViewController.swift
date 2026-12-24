import KudariCore
import UIKit

/// Pick a place to drive to: home, favorites and recent places, or a search.
final class SearchViewController: ListViewController, UISearchBarDelegate {
    private struct Section {
        let title: String?
        let places: [Place]
    }

    private let near: Stage.Spot?
    private let onPick: (Place) -> Void
    private let service = PlaceSearchService()
    private let searchBar = UISearchBar()
    private var results: [Place] = []
    private var sections: [Section] = []
    private var isSearching = false
    private var pending: DispatchWorkItem?

    private let voice = VoiceSearch()
    /// While driving, a place is said or picked, not typed. Typing is only for a passenger.
    private var handsFree: Bool

    init(near: Stage.Spot?, handsFree: Bool = false, onPick: @escaping (Place) -> Void) {
        self.near = near
        self.handsFree = handsFree
        self.onPick = onPick
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        searchBar.placeholder = "Where to?"
        searchBar.delegate = self
        searchBar.autocorrectionType = .no
        searchBar.showsBookmarkButton = true
        showMicrophone()
        navigationItem.titleView = searchBar
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
        tableView.keyboardDismissMode = .onDrag
        reload()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard typed.isEmpty else { return }
        if handsFree { listen() } else { searchBar.becomeFirstResponder() }
    }

    // MARK: Voice

    private func showMicrophone() {
        let icon = UIImage(systemName: voice.isListening ? "waveform" : "mic.fill")?.withTintColor(Theme.accent, renderingMode: .alwaysOriginal)
        searchBar.setImage(icon, for: .bookmark, state: .normal)
        searchBar.placeholder = voice.isListening ? "Say a place" : "Where to?"
    }

    private func listen() {
        searchBar.resignFirstResponder()
        voice.start(words: { [weak self] text in
            guard let self = self else { return }
            self.searchBar.text = text
            self.searchBar(self.searchBar, textDidChange: text)
        }, end: { [weak self] failure in
            self?.showMicrophone()
            switch failure {
            case .notAllowed: self?.showAlert("Kudari can't listen", "Allow Microphone and Speech Recognition for Kudari in the iPhone's settings.")
            case .notWorking: self?.showAlert("That didn't work", "Speech needs internet. Try again, or pick a saved place.")
            case nil: break
            }
        })
        showMicrophone()
    }

    func searchBarBookmarkButtonClicked(_ searchBar: UISearchBar) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if voice.isListening { voice.stop() } else { listen() }
    }

    func searchBarShouldBeginEditing(_ searchBar: UISearchBar) -> Bool {
        guard handsFree else {
            voice.stop()
            return true
        }
        let ask = UIAlertController(title: "You're driving", message: "Only a passenger should type now.", preferredStyle: .alert)
        ask.addAction(UIAlertAction(title: "I'm a passenger", style: .default) { [weak self] _ in
            self?.handsFree = false
            self?.searchBar.becomeFirstResponder()
        })
        ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(ask, animated: true)
        return false
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pending?.cancel()
        service.cancel()
        voice.stop()
    }

    /// Searches for something that was not typed here.
    func type(_ text: String) {
        loadViewIfNeeded()
        searchBar.text = text
        searchBar(searchBar, textDidChange: text)
    }

    @objc private func close() { dismiss(animated: true) }

    private var typed: String { (searchBar.text ?? "").trimmingCharacters(in: .whitespaces) }

    private func reload() {
        if typed.count < 2 {
            let store = PlaceStore.shared
            sections = [
                Section(title: "Home", places: store.home.map { [$0] } ?? []),
                Section(title: "Favorites", places: store.favorites),
                Section(title: "Recent", places: store.recents)
            ].filter { !$0.places.isEmpty }
        } else {
            sections = [Section(title: nil, places: results)]
        }
        let empty = sections.allSatisfy { $0.places.isEmpty }
        let note = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
        note.textAlignment = .center
        note.text = typed.count < 2 ? "Search for a place or an address, or paste a link from a map app."
            : isSearching ? "Searching…" : "Nothing found. Check the spelling or the connection."
        tableView.backgroundView = empty ? note : nil
        tableView.reloadData()
    }

    // MARK: Searching

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        pending?.cancel()
        results = []
        isSearching = typed.count >= 2
        if !isSearching { service.cancel() }
        reload()
        guard isSearching else { return }
        // Waits for a short stop in typing, to be easy on the free search server.
        let work = DispatchWorkItem { [weak self] in self?.search() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }

    private func search() {
        var words = typed, near = self.near
        // A link pasted from a map app.
        switch MapLink.parse(words) {
        case .spot(let lat, let lng, let name):
            results = [Place(link: name, lat: lat, lng: lng)]
            isSearching = false
            reload()
            return
        case .search(let text, let spot):
            words = text
            near = spot.map { Stage.Spot(lat: $0.lat, lng: $0.lng) } ?? near
        case nil: break
        }
        service.search(words, near: near) { [weak self] places, finished in
            self?.results = places
            self?.isSearching = !finished
            self?.reload()
        }
    }

    // MARK: Table

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].places.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let place = sections[indexPath.section].places[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "place") ?? RowCell(style: .subtitle, reuseIdentifier: "place")
        cell.textLabel?.text = place.name
        var detail = place.address
        if let near = near {
            let away = TripInfo.distanceLeft(near.meters(to: place.lat, place.lng), metric: Preferences.metric)
            detail = detail.isEmpty ? away : "\(away), \(detail)"
        }
        cell.detailTextLabel?.text = detail
        cell.accessoryType = PlaceStore.shared.isFavorite(place) ? .checkmark : .none
        cell.tintColor = Theme.accent
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let place = sections[indexPath.section].places[indexPath.row]
        dismiss(animated: true) { self.onPick(place) }
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let place = sections[indexPath.section].places[indexPath.row]
        let store = PlaceStore.shared
        let favorite = UIContextualAction(style: .normal, title: store.isFavorite(place) ? "Unfavorite" : "Favorite") { [weak self] _, _, done in
            store.toggleFavorite(place)
            done(true)
            self?.reload()
        }
        favorite.backgroundColor = Theme.accent
        let isHome = store.home?.isSameSpot(as: place) ?? false
        let home = UIContextualAction(style: .normal, title: isHome ? "Not home" : "Home") { [weak self] _, _, done in
            store.home = isHome ? nil : place
            done(true)
            self?.reload()
        }
        home.backgroundColor = .systemBlue
        var actions = [favorite, home]
        if sections[indexPath.section].title == "Recent" {
            actions.insert(UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
                store.removeRecent(place)
                done(true)
                self?.reload()
            }, at: 0)
        }
        let swipe = UISwipeActionsConfiguration(actions: actions)
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }
}
