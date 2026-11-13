class NozzleItem {
  /// Permanent database UUID. Names and legacy numeric keys are not identities.
  final String id;
  final String? displayName;
  final int nozzleNumber;
  final String productName; // 'PMS' or 'AGO'
  final String tankCode; // 'T1', 'T2', 'T3'
  double openingReading;
  double? closingReading;

  /// Retail price of the product this pump dispenses. A Director price
  /// directive updates it in place so the forecourt sells at the new price.
  double pricePerLitre;
  // Completed tariff intervals remain part of the same shift after a cutoff.
  double carriedLitres;
  double carriedSalesValue;
  bool isOpeningConfirmed;

  /// True while the pump only exists in the local outbox. The server assigns
  /// the final pump number once the queued creation has been persisted.
  bool isPendingSync;

  NozzleItem({
    this.id = '',
    this.displayName,
    required this.nozzleNumber,
    required this.productName,
    required this.tankCode,
    required this.openingReading,
    this.closingReading,
    required this.pricePerLitre,
    this.carriedLitres = 0,
    this.carriedSalesValue = 0,
    this.isOpeningConfirmed = false,
    this.isPendingSync = false,
  });

  String get label => displayName?.trim().isNotEmpty == true
      ? displayName!.trim()
      : 'Pump$nozzleNumber';

  static String validateName(String name) {
    final value = name.trim();
    if (value.isEmpty ||
        value.length > 80 ||
        RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(value)) {
      throw const FormatException(
          'Enter a pump name of 1–80 characters without control characters.');
    }
    return value;
  }

  double get litresSold {
    if (closingReading == null || closingReading! < openingReading) {
      return carriedLitres;
    }
    return carriedLitres + closingReading! - openingReading;
  }

  double get salesValue {
    final interval =
        closingReading == null ? 0.0 : closingReading! - openingReading;
    return carriedSalesValue + (interval < 0 ? 0 : interval) * pricePerLitre;
  }

  void applyPriceCutoff(double reading, double newPrice) {
    if (!reading.isFinite ||
        reading < openingReading ||
        !newPrice.isFinite ||
        newPrice <= 0) {
      throw ArgumentError(
          'A valid price and non-decreasing cutoff are required.');
    }
    final litres = reading - openingReading;
    carriedLitres += litres;
    carriedSalesValue += litres * pricePerLitre;
    openingReading = reading;
    closingReading = null;
    pricePerLitre = newPrice;
  }

  /// A supply switch changes routing, not the shift's meter baseline or totals.
  NozzleItem withSupplyingTank(String tank) => NozzleItem(
      id: id,
      displayName: displayName,
      nozzleNumber: nozzleNumber,
      productName: productName,
      tankCode: tank,
      openingReading: openingReading,
      closingReading: closingReading,
      pricePerLitre: pricePerLitre,
      carriedLitres: carriedLitres,
      carriedSalesValue: carriedSalesValue,
      isOpeningConfirmed: isOpeningConfirmed,
      isPendingSync: isPendingSync);

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'nozzleNumber': nozzleNumber,
        'productName': productName,
        'tankCode': tankCode,
        'openingReading': openingReading,
        'closingReading': closingReading,
        'pricePerLitre': pricePerLitre,
        'isOpeningConfirmed': isOpeningConfirmed,
        'isPendingSync': isPendingSync,
        'carriedLitres': carriedLitres,
        'carriedSalesValue': carriedSalesValue,
      };

  factory NozzleItem.fromJson(Map<String, dynamic> row) => NozzleItem(
        id: row['id'] as String? ?? '',
        displayName: row['displayName'] as String?,
        nozzleNumber: (row['nozzleNumber'] as num).toInt(),
        productName: row['productName'] as String,
        tankCode: row['tankCode'] as String,
        openingReading: (row['openingReading'] as num).toDouble(),
        closingReading: (row['closingReading'] as num?)?.toDouble(),
        pricePerLitre: (row['pricePerLitre'] as num).toDouble(),
        isOpeningConfirmed: row['isOpeningConfirmed'] == true,
        isPendingSync: row['isPendingSync'] == true,
        carriedLitres: (row['carriedLitres'] as num?)?.toDouble() ?? 0,
        carriedSalesValue: (row['carriedSalesValue'] as num?)?.toDouble() ?? 0,
      );
}
