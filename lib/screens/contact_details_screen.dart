import 'package:flutter/material.dart';

import '../models/scan_session.dart';
import 'export_screen.dart';

class ContactDetailsScreen extends StatefulWidget {
  final ScanSession session;
  const ContactDetailsScreen({super.key, required this.session});

  @override
  State<ContactDetailsScreen> createState() => _ContactDetailsScreenState();
}

class _ContactDetailsScreenState extends State<ContactDetailsScreen> {
  late final TextEditingController _name;
  late final TextEditingController _company;
  late final TextEditingController _phone;
  late final TextEditingController _email;

  @override
  void initState() {
    super.initState();
    final f = widget.session.cardFields;
    _name = TextEditingController(text: f['name']);
    _company = TextEditingController(text: f['company']);
    _phone = TextEditingController(text: f['phone']);
    _email = TextEditingController(text: f['email']);
  }

  @override
  void dispose() {
    _name.dispose();
    _company.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contact details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _field('Name', _name),
          _field('Company', _company),
          _field('Phone', _phone, keyboardType: TextInputType.phone),
          _field('Email', _email, keyboardType: TextInputType.emailAddress),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () {
              widget.session.cardFields
                ..['name'] = _name.text
                ..['company'] = _company.text
                ..['phone'] = _phone.text
                ..['email'] = _email.text;
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ExportScreen(session: widget.session)),
              );
            },
            child: const Text('Continue to export'),
          ),
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController controller, {TextInputType? keyboardType}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }
}
