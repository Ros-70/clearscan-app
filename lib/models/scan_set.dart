import '../services/tags.dart';
import 'scan_mode.dart';

class ScanPage {
  final int? id;
  final String scanSetId;
  final String imagePath;
  final int pageOrder;

  ScanPage({
    this.id,
    required this.scanSetId,
    required this.imagePath,
    required this.pageOrder,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'scanSetId': scanSetId,
        'imagePath': imagePath,
        'pageOrder': pageOrder,
      };

  factory ScanPage.fromMap(Map<String, Object?> map) => ScanPage(
        id: map['id'] as int?,
        scanSetId: map['scanSetId'] as String,
        imagePath: map['imagePath'] as String,
        pageOrder: map['pageOrder'] as int,
      );
}

class CardFields {
  final String name;
  final String company;
  final String phone;
  final String email;

  const CardFields({
    this.name = '',
    this.company = '',
    this.phone = '',
    this.email = '',
  });

  Map<String, String> toMap() => {
        'name': name,
        'company': company,
        'phone': phone,
        'email': email,
      };

  factory CardFields.fromMap(Map<String, Object?> map) => CardFields(
        name: map['cardName'] as String? ?? '',
        company: map['cardCompany'] as String? ?? '',
        phone: map['cardPhone'] as String? ?? '',
        email: map['cardEmail'] as String? ?? '',
      );
}

class ScanSet {
  final String id;
  final String name;
  final ScanMode mode;
  final DateTime createdAt;
  final String recognizedText;
  final CardFields? cardFields;
  final List<ScanPage> pages;
  final List<String> tags;

  ScanSet({
    required this.id,
    required this.name,
    required this.mode,
    required this.createdAt,
    this.recognizedText = '',
    this.cardFields,
    this.pages = const [],
    this.tags = const [],
  });

  ScanSet copyWith({
    String? name,
    String? recognizedText,
    CardFields? cardFields,
    List<ScanPage>? pages,
    List<String>? tags,
  }) {
    return ScanSet(
      id: id,
      name: name ?? this.name,
      mode: mode,
      createdAt: createdAt,
      recognizedText: recognizedText ?? this.recognizedText,
      cardFields: cardFields ?? this.cardFields,
      pages: pages ?? this.pages,
      tags: tags ?? this.tags,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'mode': mode.storageKey,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'recognizedText': recognizedText,
        'cardName': cardFields?.name,
        'cardCompany': cardFields?.company,
        'cardPhone': cardFields?.phone,
        'cardEmail': cardFields?.email,
        'tags': formatTags(tags),
      };

  factory ScanSet.fromMap(Map<String, Object?> map, {List<ScanPage> pages = const []}) {
    final mode = ScanModeX.fromStorageKey(map['mode'] as String);
    return ScanSet(
      id: map['id'] as String,
      name: map['name'] as String,
      mode: mode,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt'] as int),
      recognizedText: map['recognizedText'] as String? ?? '',
      cardFields: mode == ScanMode.card ? CardFields.fromMap(map) : null,
      pages: pages,
      tags: parseTags(map['tags'] as String? ?? ''),
    );
  }
}
