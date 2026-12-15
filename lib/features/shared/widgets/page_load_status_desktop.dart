import 'package:flutter/material.dart';

export 'page_load_status.dart';

class PageHeadingDesktop extends StatelessWidget {
  const PageHeadingDesktop({super.key, required this.title, required this.status});

  final Widget title;
  final Widget status;

  @override
  Widget build(BuildContext context) => Row(
    children: [Expanded(child: title), status],
  );
}

