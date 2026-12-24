import UIKit

/// Picks one file and hands over what is in it.
final class FilePicker: UIDocumentPickerViewController, UIDocumentPickerDelegate {
    private let onPick: (Data, _ name: String) -> Void

    init(types: [String], onPick: @escaping (Data, _ name: String) -> Void) {
        self.onPick = onPick
        super.init(documentTypes: types, in: .import)
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let data = try? Data(contentsOf: url)
        let name = url.deletingPathExtension().lastPathComponent
        // The picker closes itself first, so an alert about the file has a screen to show on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.onPick(data ?? Data(), name) }
    }
}
