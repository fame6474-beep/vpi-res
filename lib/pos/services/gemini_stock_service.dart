import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import '../models/models.dart';

class AiStockLineUpdate {
  String targetType; // 'product' | 'raw'
  String targetId;
  String matchedName;
  String detectedLabel;
  int productQty;
  double rawQty;
  String unit;
  bool isSetExact; // false => add (+), true => set exact (=)
  String confidence;

  AiStockLineUpdate({
    required this.targetType,
    required this.targetId,
    required this.matchedName,
    required this.detectedLabel,
    this.productQty = 0,
    this.rawQty = 0.0,
    required this.unit,
    this.isSetExact = false,
    this.confidence = 'high',
  });
}

class AiStockScanResult {
  final String invoiceNo;
  final String vendorName;
  final String notes;
  final List<AiStockLineUpdate> items;

  const AiStockScanResult({
    this.invoiceNo = '',
    this.vendorName = '',
    this.notes = '',
    required this.items,
  });
}

class GeminiStockService {
  static const List<String> _models = [
    'gemini-3.5-flash-lite',
    'gemini-2.5-flash',
  ];

  static Future<AiStockScanResult> scanInventoryUpdate({
    required String apiKey,
    Uint8List? fileBytes,
    String? mimeType,
    String? textInput,
    required bool setExactMode,
    required List<Product> products,
    required List<RawMaterial> rawMaterials,
  }) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty && !kIsWeb) {
      throw Exception('Please enter your AI Stock Scanner API Key first.');
    }
    if ((fileBytes == null || fileBytes.isEmpty) &&
        (textInput == null || textInput.trim().isEmpty)) {
      throw Exception(
          'Upload an invoice/stock photo or paste invoice text to scan.');
    }

    final productCatalogJson = products
        .map((p) => {
              'targetType': 'product',
              'id': p.id,
              'name': p.name,
              'category': p.category,
              'unit': p.unit,
              'bottleVolumeMl': p.bottleVolumeMl,
              'currentStock': p.stockLeft,
            })
        .toList();

    final rawCatalogJson = rawMaterials
        .map((r) => {
              'targetType': 'raw',
              'id': r.id,
              'name': r.name,
              'unit': r.unit,
              'currentStock': r.currentStock,
            })
        .toList();

    final modeText = setExactMode
        ? 'COUNT / SHELF AUDIT mode: extract total physical count on hand (operation="set").'
        : 'STOCK-IN / PURCHASE INVOICE mode: extract received quantities to add to stock (operation="add").';

    final prompt = '''
You are an expert hotel bar & kitchen inventory scanner for "Hotel Varkala Park International".
Task: Read the provided invoice photo/PDF and/or stock notes, match each item against our inventory catalog below, convert bottle/case/kg quantities to the catalog item's unit accurately, and return strictly valid JSON.

$modeText

UNIT CONVERSION RULES:
- If a catalog bar spirit has unit "ml" (with bottleVolumeMl typically 750ml unless specified otherwise like 1000ml/1L):
  - "2 bottles" or "2 x 750ml" => quantity = 1500, unit = "ml"
  - "1 case (12x750ml)" => quantity = 9000, unit = "ml"
  - "2 x 180ml" => quantity = 360, unit = "ml"
- For beer bottles/pints or snacks/dishes with unit "pcs":
  - "1 case (24)" => quantity = 24, unit = "pcs"
- For kitchen raw materials in "kg" or "L":
  - Convert grams to kg (e.g. 500g => 0.5) and ml to L (e.g. 2000ml => 2.0).
- Only include items you can reasonably match to the catalog. If no exact match exists, pick the closest matching product/raw item and mark confidence as "low".

CATALOG PRODUCTS:
${jsonEncode(productCatalogJson)}

KITCHEN RAW MATERIALS:
${jsonEncode(rawCatalogJson)}

${(textInput != null && textInput.trim().isNotEmpty) ? 'ADDITIONAL STAFF NOTES / INVOICE TEXT:\n${textInput.trim()}\n' : ''}
Return ONLY JSON with this schema:
{
  "invoiceNo": "string (empty if not visible)",
  "vendorName": "string (empty if not visible)",
  "notes": "short summary",
  "items": [
    {
      "targetType": "product" | "raw",
      "id": "exact id from catalog",
      "matchedName": "exact name from catalog",
      "detectedLabel": "what appeared in image/text",
      "quantity": 750,
      "unit": "ml | pcs | kg | L",
      "confidence": "high" | "medium" | "low"
    }
  ]
}
''';

    final List<Map<String, dynamic>> parts = [
      {'text': prompt},
    ];
    if (fileBytes != null && fileBytes.isNotEmpty) {
      parts.add({
        'inline_data': {
          'mime_type': (mimeType != null && mimeType.isNotEmpty)
              ? mimeType
              : 'image/jpeg',
          'data': base64Encode(fileBytes),
        },
      });
    }

    final body = jsonEncode({
      'contents': [
        {'parts': parts}
      ],
      'generationConfig': {
        'temperature': 0.1,
        'responseMimeType': 'application/json',
      },
    });

    http.Response? lastRes;
    if (cleanKey.isEmpty && kIsWeb) {
      final proxyUri = Uri.parse('${Uri.base.origin}/api/gemini/scan-inventory');
      final res = await http
          .post(
            proxyUri,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 45));
      lastRes = res;
      if (res.statusCode == 200) {
        return _parseGeminiResponse(
          res.body,
          setExactMode: setExactMode,
          products: products,
          rawMaterials: rawMaterials,
        );
      }
    } else {
      for (final model in _models) {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final res = await http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': cleanKey,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 45));
        lastRes = res;
        if (res.statusCode == 200) {
          return _parseGeminiResponse(
            res.body,
            setExactMode: setExactMode,
            products: products,
            rawMaterials: rawMaterials,
          );
        }
        if (res.statusCode == 400 || res.statusCode == 401 || res.statusCode == 403) {
          break;
        }
      }
    }

    String apiErr = 'AI scanner request failed (${lastRes?.statusCode ?? 0}).';
    if (lastRes != null && lastRes.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(lastRes.body);
        final msg = decoded['error']?['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          apiErr = msg;
        }
      } catch (_) {}
    }
    throw Exception(apiErr);
  }

  static AiStockScanResult _parseGeminiResponse(
    String rawBody, {
    required bool setExactMode,
    required List<Product> products,
    required List<RawMaterial> rawMaterials,
  }) {
    final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) {
      throw Exception('AI scanner returned no results for this scan.');
    }
    final content = candidates.first['content'] as Map<String, dynamic>? ?? {};
    final parts = content['parts'] as List<dynamic>? ?? const [];
    final text = parts
        .whereType<Map>()
        .where((p) => p['thought'] != true && p['text'] != null)
        .map((p) => p['text'].toString())
        .join('\n')
        .trim();
    final cleaned = _stripJsonFences(text);
    final jsonMap = jsonDecode(cleaned) as Map<String, dynamic>;

    final rawItems = jsonMap['items'] as List<dynamic>? ?? const [];
    final List<AiStockLineUpdate> parsed = [];
    for (final entry in rawItems) {
      if (entry is! Map) continue;
      final m = Map<String, dynamic>.from(entry);
      final tType = m['targetType']?.toString() == 'raw' ? 'raw' : 'product';
      final id = m['id']?.toString() ?? '';
      final matchedName = m['matchedName']?.toString() ?? '';
      final detected = m['detectedLabel']?.toString() ?? matchedName;
      final qtyNum = (m['quantity'] as num?)?.toDouble() ?? 0.0;
      if (qtyNum <= 0) continue;

      if (tType == 'raw') {
        final found = rawMaterials.where((r) => r.id == id).firstOrNull ??
            _fuzzyFindRaw(matchedName, rawMaterials);
        if (found == null) continue;
        parsed.add(
          AiStockLineUpdate(
            targetType: 'raw',
            targetId: found.id,
            matchedName: found.name,
            detectedLabel: detected,
            rawQty: qtyNum,
            unit: found.unit,
            isSetExact: setExactMode,
            confidence: m['confidence']?.toString() ?? 'medium',
          ),
        );
      } else {
        final found = products.where((p) => p.id == id).firstOrNull ??
            _fuzzyFindProduct(matchedName, products);
        if (found == null) continue;
        parsed.add(
          AiStockLineUpdate(
            targetType: 'product',
            targetId: found.id,
            matchedName: found.name,
            detectedLabel: detected,
            productQty: qtyNum.round(),
            unit: found.unit,
            isSetExact: setExactMode,
            confidence: m['confidence']?.toString() ?? 'medium',
          ),
        );
      }
    }

    return AiStockScanResult(
      invoiceNo: jsonMap['invoiceNo']?.toString().trim() ?? '',
      vendorName: jsonMap['vendorName']?.toString().trim() ?? '',
      notes: jsonMap['notes']?.toString().trim() ?? '',
      items: parsed,
    );
  }

  static String _stripJsonFences(String raw) {
    var t = raw.trim();
    if (t.startsWith('```')) {
      final firstNewline = t.indexOf('\n');
      if (firstNewline > 0) {
        t = t.substring(firstNewline + 1);
      }
      if (t.endsWith('```')) {
        t = t.substring(0, t.length - 3);
      }
    }
    return t.trim();
  }

  static Product? _fuzzyFindProduct(String q, List<Product> products) {
    final clean = q.toLowerCase().trim();
    if (clean.isEmpty) return null;
    for (final p in products) {
      if (p.name.toLowerCase() == clean) return p;
    }
    for (final p in products) {
      if (p.name.toLowerCase().contains(clean) ||
          clean.contains(p.name.toLowerCase().replaceAll(' 30ml', ''))) {
        return p;
      }
    }
    return null;
  }

  static RawMaterial? _fuzzyFindRaw(String q, List<RawMaterial> raws) {
    final clean = q.toLowerCase().trim();
    if (clean.isEmpty) return null;
    for (final r in raws) {
      if (r.name.toLowerCase() == clean) return r;
    }
    for (final r in raws) {
      if (r.name.toLowerCase().contains(clean) ||
          clean.contains(r.name.toLowerCase())) {
        return r;
      }
    }
    return null;
  }
}
