class SchemaAttribute {
  final String key;
  final String label;
  final String type; // text, number, select, date
  final List<String> choices;
  final bool required;

  SchemaAttribute({
    required this.key,
    required this.label,
    required this.type,
    this.choices = const [],
    this.required = false,
  });

  factory SchemaAttribute.fromJson(Map<String, dynamic> j) {
    final rawChoices = j['choices'];
    final choicesList = <String>[];
    if (rawChoices is List) {
      for (final c in rawChoices) {
        if (c != null) choicesList.add(c.toString());
      }
    }

    return SchemaAttribute(
      key: j['key']?.toString() ?? '',
      label: j['label']?.toString() ?? '',
      type: j['type']?.toString() ?? 'text',
      choices: choicesList,
      required: j['required'] == true || j['required'] == 1 || j['required'] == '1' || j['required'] == 'true',
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'type': type,
    'choices': choices,
    'required': required,
  };
}

class SchemaOptionTemplateValue {
  final String name;
  final String? swatchHex;
  final double defaultPriceDelta;

  SchemaOptionTemplateValue({
    required this.name,
    this.swatchHex,
    this.defaultPriceDelta = 0.0,
  });

  factory SchemaOptionTemplateValue.fromJson(Map<String, dynamic> j) => SchemaOptionTemplateValue(
    name: j['name']?.toString() ?? '',
    swatchHex: j['swatch_hex']?.toString(),
    defaultPriceDelta: double.tryParse(j['default_price_delta']?.toString() ?? '0') ?? 0.0,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'swatch_hex': swatchHex,
    'default_price_delta': defaultPriceDelta,
  };
}

class SchemaOptionTemplate {
  final String key;
  final String name;
  final String displayType; // chips, swatch, list
  final int minSelect;
  final int maxSelect;
  final bool isVariantAxis;
  final String requirement; // required, suggested
  final bool locked;
  final bool allowCustomValues;
  final List<SchemaOptionTemplateValue> values;

  bool get isRequired => requirement == 'required';

  SchemaOptionTemplate({
    required this.key,
    required this.name,
    this.displayType = 'chips',
    this.minSelect = 0,
    this.maxSelect = 1,
    this.isVariantAxis = false,
    this.requirement = 'suggested',
    this.locked = false,
    this.allowCustomValues = true,
    this.values = const [],
  });

  factory SchemaOptionTemplate.fromJson(Map<String, dynamic> j) {
    final rawValues = j['values'];
    final valuesList = <SchemaOptionTemplateValue>[];
    if (rawValues is List) {
      for (final v in rawValues) {
        if (v is Map) {
          valuesList.add(SchemaOptionTemplateValue.fromJson(Map<String, dynamic>.from(v)));
        }
      }
    }

    return SchemaOptionTemplate(
      key: j['key']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      displayType: j['display_type']?.toString() ?? 'chips',
      minSelect: j['min_select'] is int ? j['min_select'] : (int.tryParse(j['min_select']?.toString() ?? '0') ?? 0),
      maxSelect: j['max_select'] is int ? j['max_select'] : (int.tryParse(j['max_select']?.toString() ?? '1') ?? 1),
      isVariantAxis: j['is_variant_axis'] == true || j['is_variant_axis'] == 1 || j['is_variant_axis'] == '1' || j['is_variant_axis'] == 'true',
      requirement: j['requirement']?.toString() ?? 'suggested',
      locked: j['locked'] == true || j['locked'] == 1 || j['locked'] == '1' || j['locked'] == 'true',
      allowCustomValues: j['allow_custom_values'] == null ? true : (j['allow_custom_values'] == true || j['allow_custom_values'] == 1 || j['allow_custom_values'] == '1' || j['allow_custom_values'] == 'true'),
      values: valuesList,
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'display_type': displayType,
    'min_select': minSelect,
    'max_select': maxSelect,
    'is_variant_axis': isVariantAxis,
    'requirement': requirement,
    'locked': locked,
    'allow_custom_values': allowCustomValues,
    'values': values.map((v) => v.toJson()).toList(),
  };
}

class ItemSchema {
  final int version;
  final String? categorySlug;
  final String? categoryName;
  final bool optionsEnabled;
  final String variantStock; // off, optional, required
  final bool requireItemImage;
  final bool requirePrepTime;
  final bool prescriptionFlag;
  final Map<String, int> limits;
  final List<SchemaAttribute> attributes;
  final List<SchemaOptionTemplate> optionTemplates;

  ItemSchema({
    this.version = 1,
    this.categorySlug,
    this.categoryName,
    this.optionsEnabled = true,
    this.variantStock = 'optional',
    this.requireItemImage = false,
    this.requirePrepTime = false,
    this.prescriptionFlag = false,
    this.limits = const {},
    this.attributes = const [],
    this.optionTemplates = const [],
  });

  factory ItemSchema.fromJson(Map<String, dynamic> json) {
    final root = json['item_schema'] is Map ? Map<String, dynamic>.from(json['item_schema']) : json;
    final slug = json['slug']?.toString() ?? json['category_slug']?.toString();
    final name = json['category']?.toString() ?? json['name']?.toString();

    final rawLimits = root['limits'];
    final limitsMap = <String, int>{};
    if (rawLimits is Map) {
      rawLimits.forEach((k, v) {
        final val = int.tryParse(v?.toString() ?? '');
        if (val != null) limitsMap[k.toString()] = val;
      });
    }

    final rawAttrs = root['attributes'];
    final attrsList = <SchemaAttribute>[];
    if (rawAttrs is List) {
      for (final a in rawAttrs) {
        if (a is Map) {
          attrsList.add(SchemaAttribute.fromJson(Map<String, dynamic>.from(a)));
        }
      }
    }

    final rawTemplates = root['option_templates'];
    final templatesList = <SchemaOptionTemplate>[];
    if (rawTemplates is List) {
      for (final t in rawTemplates) {
        if (t is Map) {
          templatesList.add(SchemaOptionTemplate.fromJson(Map<String, dynamic>.from(t)));
        }
      }
    }

    return ItemSchema(
      version: root['version'] is int ? root['version'] : (int.tryParse(root['version']?.toString() ?? '1') ?? 1),
      categorySlug: slug,
      categoryName: name,
      optionsEnabled: root['options_enabled'] == null ? true : (root['options_enabled'] == true || root['options_enabled'] == 1 || root['options_enabled'] == '1' || root['options_enabled'] == 'true'),
      variantStock: root['variant_stock']?.toString() ?? 'optional',
      requireItemImage: root['require_item_image'] == true || root['require_item_image'] == 1 || root['require_item_image'] == '1' || root['require_item_image'] == 'true',
      requirePrepTime: root['require_prep_time'] == true || root['require_prep_time'] == 1 || root['require_prep_time'] == '1' || root['require_prep_time'] == 'true',
      prescriptionFlag: root['prescription_flag'] == true || root['prescription_flag'] == 1 || root['prescription_flag'] == '1' || root['prescription_flag'] == 'true',
      limits: limitsMap,
      attributes: attrsList,
      optionTemplates: templatesList,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    if (categorySlug != null) 'category_slug': categorySlug,
    if (categoryName != null) 'category_name': categoryName,
    'options_enabled': optionsEnabled,
    'variant_stock': variantStock,
    'require_item_image': requireItemImage,
    'require_prep_time': requirePrepTime,
    'prescription_flag': prescriptionFlag,
    'limits': limits,
    'attributes': attributes.map((a) => a.toJson()).toList(),
    'option_templates': optionTemplates.map((t) => t.toJson()).toList(),
  };
}
