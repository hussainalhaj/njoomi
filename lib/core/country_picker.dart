import 'package:flutter/material.dart';

import '../l10n/ar.dart';
import 'countries.dart';
import '../l10n/lang.dart';

/// Searchable list of every country (Arabic names). Returns the chosen country.
Future<Country?> pickCountry(BuildContext context) => showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CountrySheet(),
    );

class _CountrySheet extends StatefulWidget {
  const _CountrySheet();
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final query = q.trim().toLowerCase();
    final list = query.isEmpty
        ? allCountries
        : allCountries.where((c) => c.name.contains(query) || c.code.toLowerCase() == query).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(prefixIcon: Icon(Icons.search), labelText: tr('ابحث عن الدولة', 'Search for a country')),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final x = list[i];
              return ListTile(
                title: Text(x.name),
                subtitle: Text(x.zones.length == 1 ? x.zones.first.$2 : tr('${x.zones.length} مناطق زمنية', '${x.zones.length} time zones')),
                onTap: () => Navigator.pop(context, x),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Country + time-zone fields. The zone always belongs to the chosen country:
/// one-zone countries set it automatically, others offer only their own zones.
class CountryTimeZoneFields extends StatelessWidget {
  const CountryTimeZoneFields({super.key, required this.country, required this.timeZone, required this.onChanged});
  final String country;
  final String timeZone;
  final void Function(String country, String timeZone) onChanged;

  @override
  Widget build(BuildContext context) {
    final c = countryByCode(country);
    final zones = c?.zones ?? const <(String, String)>[];
    final zoneValue = zones.any((z) => z.$1 == timeZone) ? timeZone : (zones.isEmpty ? null : zones.first.$1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () async {
          final picked = await pickCountry(context);
          if (picked != null) onChanged(picked.code, picked.zones.first.$1);
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: Ar.country, suffixIcon: Icon(Icons.arrow_drop_down)),
          child: Text(c?.name ?? country),
        ),
      ),
      const SizedBox(height: 14),
      if (zones.length > 1)
        DropdownButtonFormField<String>(
          key: ValueKey('tz-$country'),
          value: zoneValue,
          isExpanded: true,
          decoration: InputDecoration(labelText: Ar.timeZone, helperText: tr('يُحدد بداية اليوم الجديد للأنشطة', 'Sets when a new activity day starts')),
          items: [for (final z in zones) DropdownMenuItem(value: z.$1, child: Text(z.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => onChanged(country, v!),
        )
      else
        InputDecorator(
          decoration: InputDecoration(labelText: Ar.timeZone, helperText: tr('يُحدد بداية اليوم الجديد للأنشطة', 'Sets when a new activity day starts')),
          child: Text(zones.isEmpty ? timeZone : zones.first.$2),
        ),
    ]);
  }
}
