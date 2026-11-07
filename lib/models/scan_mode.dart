enum ScanMode { document, card, photo }

extension ScanModeX on ScanMode {
  String get storageKey => switch (this) {
        ScanMode.document => 'document',
        ScanMode.card => 'card',
        ScanMode.photo => 'photo',
      };

  String get label => switch (this) {
        ScanMode.document => 'Document',
        ScanMode.card => 'Business card',
        ScanMode.photo => 'Photo',
      };

  static ScanMode fromStorageKey(String key) => switch (key) {
        'card' => ScanMode.card,
        'photo' => ScanMode.photo,
        _ => ScanMode.document,
      };
}
