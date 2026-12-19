import '../utils/normalize_search.dart';

const centralOffices = <String, String>{
  'GESCON': 'Gestión de la Información Científica',
  'OGA / OA': 'Oficina de Administración',
  'OPP': 'Oficina de Planeamiento y Presupuesto',
  'OAJ': 'Oficina de Asesoría Jurídica',
  'OCI': 'Órgano de Control Institucional',
  'OCT': 'Oficina de Cooperación Técnica',
  'OGTI / TI': 'Tecnologías de la Información',
  'DBIO': 'Diversidad Biológica Terrestre',
  'BOSQUES': 'Manejo Integral del Bosque',
  'SOCIODIVERSIDAD': 'Sociedades Amazónicas',
  'PE / GG': 'Presidencia Ejecutiva / Gerencia General',
};

const workModalities = ['Híbrido', 'Presencial', 'Remoto'];

String? selectionValue(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty || text.toLowerCase() == 'seleccionar' ? null : text;
}

String? officeCode(Object? value) {
  final text = selectionValue(value);
  if (text == null) return null;
  final normalized = normalizeSearch(text);
  final code = normalized
      .split(RegExp(r'\s*[-–—:]\s*'))
      .first
      .replaceAll(RegExp(r'\s+'), '')
      .toUpperCase();
  for (final entry in centralOffices.entries) {
    if (entry.key.replaceAll(' ', '') == code ||
        entry.key.split(' / ').contains(code) ||
        normalizeSearch(entry.value) == normalized) {
      return entry.key;
    }
  }
  return null;
}

String? modalityName(Object? value) {
  final text = selectionValue(value);
  if (text == null) return null;
  return workModalities
      .where((name) => normalizeSearch(name) == normalizeSearch(text))
      .firstOrNull;
}
