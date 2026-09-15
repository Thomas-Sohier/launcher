import 'package:meta/meta.dart';

@immutable
class MoonlightHost {
  const MoonlightHost({
    required this.id,
    required this.name,
    required this.address,
  });

  final String id;
  final String name;
  final String address;

  factory MoonlightHost.fromMap(Map<String, dynamic> map) {
    final id = map['id'];
    final address = map['address'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Moonlight host requires an id');
    }
    if (address is! String || address.trim().isEmpty) {
      throw FormatException('Moonlight host "$id" requires an address');
    }
    return MoonlightHost(
      id: id.trim(),
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? (map['name'] as String).trim()
          : id.trim(),
      address: address.trim(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'address': address,
      };

  @override
  bool operator ==(Object other) =>
      other is MoonlightHost &&
      id == other.id &&
      name == other.name &&
      address == other.address;

  @override
  int get hashCode => Object.hash(id, name, address);
}
