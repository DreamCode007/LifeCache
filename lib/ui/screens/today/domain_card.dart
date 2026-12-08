import 'package:flutter/material.dart';

import '../../../core/models/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/chips.dart';

/// The large coloured card from the home screen: title, subtitle, a "+" and a stack of sources.
class DomainCard extends StatelessWidget {
  const DomainCard({super.key, required this.domain, required this.count, required this.sources, required this.onTap, required this.onAdd});

  final LifeDomain domain;
  final int count;
  final List<String> sources;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  static const double radius = 28;

  static Widget fill(LifeDomain d, {double r = radius}) => DecoratedBox(
        decoration: BoxDecoration(color: AppColors.forDomain(d), borderRadius: BorderRadius.circular(r)),
        child: const SizedBox.expand(),
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${domain.title}, $count events',
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          height: 176,
          child: Stack(
            children: [
              Positioned.fill(child: Hero(tag: 'domain_${domain.name}', child: fill(domain))),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(domain.title, style: AppText.display(30, color: AppColors.white))),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onAdd,
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.add_rounded, size: 40, color: AppColors.white),
                            ),
                          ),
                        ],
                      ),
                      Text(domain.subtitle, style: AppText.body(14, color: AppColors.white.withValues(alpha: 0.82))),
                      const Spacer(),
                      Row(
                        children: [
                          if (sources.isNotEmpty) SourceStack(sources, max: 4) else Text('No signals yet', style: AppText.body(12.5, color: AppColors.white.withValues(alpha: 0.8))),
                          const Spacer(),
                          Text(
                            count == 0 ? '' : '$count ${count == 1 ? 'moment' : 'moments'}',
                            style: AppText.body(12.5, weight: FontWeight.w700, color: AppColors.white),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
