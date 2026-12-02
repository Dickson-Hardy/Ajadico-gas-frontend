enum CustomerCreditStatus {
  current,
  overdue,
  settled,
}

class CreditCustomer {
  final String id;
  final String name;
  final double outstanding;
  final String lastRepayment;
  final String dueDate;
  final CustomerCreditStatus status;

  /// Set by a director per customer. When true, every credit sale for
  /// this customer needs a photo of the signed requisition slip.
  final bool requiresRequisitionSlip;

  const CreditCustomer({
    required this.id,
    required this.name,
    required this.outstanding,
    required this.lastRepayment,
    required this.dueDate,
    required this.status,
    this.requiresRequisitionSlip = true,
  });

  CreditCustomer copyWith({
    double? outstanding,
    String? lastRepayment,
    CustomerCreditStatus? status,
    bool? requiresRequisitionSlip,
  }) =>
      CreditCustomer(
        id: id,
        name: name,
        outstanding: outstanding ?? this.outstanding,
        lastRepayment: lastRepayment ?? this.lastRepayment,
        dueDate: dueDate,
        status: status ?? this.status,
        requiresRequisitionSlip:
            requiresRequisitionSlip ?? this.requiresRequisitionSlip,
      );
}
