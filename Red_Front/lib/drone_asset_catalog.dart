const _fallbackDroneAsset = 'assets/images/drone_mavic_3.png';

const _droneAssets = <(String, String)>[
  ('phantom4prov2', 'assets/dji professional/dji-phantom-4-pro-v2..png'),
  ('phantom4advanced', 'assets/dji professional/dji-phantom-4-advanced..png'),
  ('phantom4pro', 'assets/dji professional/dji-phantom-4-pro..png'),
  ('phantom4', 'assets/dji professional/dji-phantom-4..png'),
  ('phantom3professional', 'assets/dji professional/dji-phantom-3-professional.png'),
  ('phantom3standard', 'assets/dji professional/dji-phantom-3-standard..png'),
  ('phantom3pro', 'assets/dji professional/dji-phantom-3-professional.png'),
  ('phantom3se', 'assets/dji professional/dji-phantom-3-se..png'),
  ('phantom3', 'assets/dji professional/dji-phantom-3.png'),
  ('phantom2vision', 'assets/dji professional/dji-phantom-2-vision..png'),
  ('phantom2', 'assets/dji professional/dji-phantom-2..png'),
  ('phantomfc40', 'assets/dji professional/dji-phantom-fc40..png'),
  ('phantomvision', 'assets/dji professional/phantom-vision_.jpg'),
  ('inspire1pro', 'assets/dji professional/dji-inspire-1-pro..png'),
  ('inspire1raw', 'assets/dji professional/dji-inspire-1-raw..png'),
  ('inspire1', 'assets/dji professional/dji-inspire-1..png'),
  ('inspire2', 'assets/dji professional/dji-inspire-2..png'),
  ('inspire3', 'assets/dji professional/dji-inspire-3..png'),
  ('mini5pro', 'assets/dji consumer/dji-mini-5-pro..png'),
  ('mini4pro', 'assets/dji consumer/dji-mini-4-pro.png'),
  ('mini4k', 'assets/dji consumer/dji-mini-4k..png'),
  ('mini3pro', 'assets/dji consumer/dji-mini-3-pro..png'),
  ('mini2se', 'assets/dji consumer/dji-mini-2-se..png'),
  ('mini2', 'assets/dji consumer/dji-mini-2.png'),
  ('minise', 'assets/dji consumer/dji-mini-se.png'),
  ('air3s', 'assets/dji consumer/drone_air_3s.png'),
  ('air3', 'assets/dji consumer/dji-air-3..png'),
  ('air2s', 'assets/dji consumer/dji-air-2s.png'),
  ('mavicair2', 'assets/dji consumer/dji-mavic-air-2.png'),
  ('mavicair', 'assets/dji consumer/dji-mavic-air..png'),
  ('mavic4pro', 'assets/dji consumer/dji-mavic-4-pro..png'),
  ('mavic3cine', 'assets/dji consumer/dji-mavic-3-cine..png'),
  ('mavic3classic', 'assets/dji consumer/dji-mavic-3-classic..png'),
  ('mavic3pro', 'assets/dji consumer/dji-mavic-3-pro.png'),
  ('mavic3', 'assets/dji consumer/dji-mavic-3..png'),
  ('mavic2pro', 'assets/dji consumer/dji-mavic-2-pro..png'),
  ('mavicpro', 'assets/dji consumer/dji-mavic-pro..png'),
  ('avata360', 'assets/dji consumer/dji-avata-360..png'),
  ('avata2', 'assets/dji consumer/dji-avata-2..png'),
  ('flip', 'assets/dji consumer/dji-flip..png'),
  ('neo2', 'assets/dji consumer/6-dji-neo-2.png'),
  ('neo', 'assets/dji consumer/dji-neo.png'),
  ('spark', 'assets/dji consumer/dji-spark.png'),
  ('litox1', 'assets/dji consumer/dji-lito-x1..png'),
];

String droneAssetFor(String description) {
  final normalized = description.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  for (final (model, asset) in _droneAssets) {
    if (normalized.contains(model)) return asset;
  }
  return _fallbackDroneAsset;
}
