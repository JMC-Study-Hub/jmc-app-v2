part of 'account_support_page.dart';

const _supportInformation = <Widget>[
  Text('Frequently asked questions'),
  ExpansionTile(
    title: Text('Account and sign-in'),
    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      ListTile(
        title: Text('Where can I start password recovery?'),
        subtitle: Text('On the sign-in screen, choose Forgot password?'),
      ),
    ],
  ),
  ExpansionTile(
    title: Text('Courses and learning'),
    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      ListTile(
        title: Text('Where do I find courses I am enrolled in?'),
        subtitle: Text(
          'Sign in and open My Learning. Course access is checked for each course.',
        ),
      ),
      ListTile(
        title: Text('Where can I buy a paid course?'),
        subtitle: Text(websitePurchaseInformation),
      ),
    ],
  ),
  ExpansionTile(
    title: Text('Notifications'),
    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      ListTile(
        title: Text('Where can I see notifications?'),
        subtitle: Text('Open Notifications from Home.'),
      ),
    ],
  ),
  SizedBox(height: 16),
  Text('Support channels'),
  _CopyableReference(
    title: 'Support email',
    description: 'support@jmcstudyhub.com',
    copyLabel: 'Copy support email',
  ),
  _CopyableReference(
    title: 'Telephone',
    description: '+91 82986 28674',
    value: '+918298628674',
    copyLabel: 'Copy telephone number',
  ),
  _CopyableReference(
    title: 'WhatsApp',
    description: '+91 82986 28674',
    value: 'https://wa.me/918298628674',
    copyLabel: 'Copy WhatsApp link',
  ),
  _CopyableReference(
    title: 'Office',
    description: _supportOffice,
    copyLabel: 'Copy office address',
  ),
  ListTile(
    title: Text('Grievance coordinator'),
    subtitle: Text('Mr. Shyam Sundar\nStudent Grievance & Support Coordinator'),
  ),
];

const _legalInformation = <Widget>[
  Text('Official website policy references. Approval for V2 is pending.'),
  _CopyableReference(
    title: 'Privacy Policy',
    description: _privacyPolicyUrl,
    copyLabel: 'Copy privacy policy link',
  ),
  Text('The current website privacy policy references Proctur.'),
  _CopyableReference(
    title: 'Terms of Service',
    description: _termsOfServiceUrl,
    copyLabel: 'Copy terms of service link',
  ),
  SizedBox(height: 16),
  Text('Application disclosures'),
  ListTile(
    title: Text('Course purchases'),
    subtitle: Text('Paid courses are purchased on the website.'),
  ),
];

const _supportOffice =
    'Tiger Chowk, Shatabdipuram, DD Nagar, Gwalior, Madhya Pradesh \u2013 474005, India.';
const _privacyPolicyUrl = 'https://jmcstudyhub.com/privacy-policy/';
const _termsOfServiceUrl = 'https://jmcstudyhub.com/terms-of-service/';

class _CopyableReference extends StatelessWidget {
  const _CopyableReference({
    required this.title,
    required this.description,
    this.value,
    required this.copyLabel,
  });

  final String title;
  final String description;
  final String? value;
  final String copyLabel;

  Future<void> _copy(BuildContext context) async {
    var message = 'Copied to clipboard.';
    try {
      await Clipboard.setData(ClipboardData(text: value ?? description));
    } catch (_) {
      message = 'Could not copy this information.';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(description),
    trailing: IconButton(
      tooltip: copyLabel,
      icon: const Icon(Icons.copy_outlined),
      onPressed: () => _copy(context),
    ),
  );
}
