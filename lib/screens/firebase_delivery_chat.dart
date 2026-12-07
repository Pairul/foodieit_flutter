import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class FirebaseDeliveryChatApp extends StatefulWidget {
  const FirebaseDeliveryChatApp({super.key});

  @override
  State<FirebaseDeliveryChatApp> createState() =>
      _FirebaseDeliveryChatAppState();
}

class _FirebaseDeliveryChatAppState extends State<FirebaseDeliveryChatApp> {
  late final _setup = Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
      appId: String.fromEnvironment('FIREBASE_APP_ID'),
      messagingSenderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
      projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    ),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Foodieit Delivery Chat',
        theme: FoodieitTheme.light,
        home: FutureBuilder(
          future: _setup,
          builder: (context, setup) {
            if (setup.hasError) {
              return const _Notice(
                  'Could not connect to Firebase. Check the app configuration.');
            }
            if (!setup.hasData) return const _Loading();
            return StreamBuilder<User?>(
              stream: FirebaseAuth.instance.authStateChanges(),
              builder: (context, session) {
                if (session.hasError)
                  return const _Notice('Could not restore your session.');
                if (session.connectionState == ConnectionState.waiting)
                  return const _Loading();
                final user = session.data;
                return user == null
                    ? const _SignIn()
                    : _DeliveryInbox(key: ValueKey(user.uid), uid: user.uid);
              },
            );
          },
        ),
      );
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
            child: Padding(
                padding: const EdgeInsets.all(24), child: Text(message))),
      );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
}

class _SignIn extends StatefulWidget {
  const _SignIn();

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      final message = error.code == 'network-request-failed'
          ? 'Check your connection and try again.'
          : 'Could not sign in. Check your email and password.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Delivery chat')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Enter your email' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: 'Password'),
                    validator: (value) =>
                        value!.isEmpty ? 'Enter your password' : null,
                    onFieldSubmitted: (_) => _signIn(),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                      onPressed: _busy ? null : _signIn,
                      child: Text(_busy ? 'Signing in…' : 'Sign in')),
                ],
              ),
            ),
          ),
        ),
      );
}

typedef _Data = Map<String, dynamic>;

class _DeliveryInbox extends StatefulWidget {
  const _DeliveryInbox({super.key, required this.uid});
  final String uid;

  @override
  State<_DeliveryInbox> createState() => _DeliveryInboxState();
}

class _DeliveryInboxState extends State<_DeliveryInbox> {
  late final _profile = FirebaseFirestore.instance
      .collection('users')
      .doc(widget.uid)
      .snapshots();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Delivery chats'),
          actions: [
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                try {
                  await FirebaseAuth.instance.signOut();
                } on FirebaseAuthException {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Could not sign out. Try again.')));
                  }
                }
              },
            ),
          ],
        ),
        body: StreamBuilder<DocumentSnapshot<_Data>>(
          stream: _profile,
          builder: (context, profile) {
            if (profile.hasError)
              return const Center(child: Text('Could not load your profile.'));
            if (!profile.hasData)
              return const Center(child: CircularProgressIndicator());
            final role = profile.data!.data()?['role'];
            if (role != 'customer' && role != 'rider') {
              return const Center(
                  child: Text('A customer or rider profile is required.'));
            }
            final isCustomer = role == 'customer';
            return _OrderChats(
              key: ValueKey(role),
              uid: widget.uid,
              isCustomer: isCustomer,
            );
          },
        ),
      );
}

class _OrderChats extends StatefulWidget {
  const _OrderChats({super.key, required this.uid, required this.isCustomer});
  final String uid;
  final bool isCustomer;

  @override
  State<_OrderChats> createState() => _OrderChatsState();
}

class _OrderChatsState extends State<_OrderChats> {
  late final _orders = FirebaseFirestore.instance
      .collection('orders')
      .where(widget.isCustomer ? 'customerId' : 'riderId',
          isEqualTo: widget.uid)
      .snapshots();

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<_Data>>(
        stream: _orders,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const Center(child: Text('Could not load your deliveries.'));
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator());
          final orders = snapshot.data!.docs
              .where((order) => order.data()['riderId'] is String)
              .toList()
            ..sort((a, b) {
              final aTime = a.data()['createdAt'];
              final bTime = b.data()['createdAt'];
              final aMillis =
                  aTime is Timestamp ? aTime.millisecondsSinceEpoch : 0;
              final bMillis =
                  bTime is Timestamp ? bTime.millisecondsSinceEpoch : 0;
              return bMillis.compareTo(aMillis);
            });
          if (orders.isEmpty)
            return const Center(
                child: Text('Chats appear when a rider is assigned.'));
          return ListView.builder(
            itemCount: orders.length,
            itemBuilder: (context, index) {
              final order = orders[index];
              return ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: Text('Order #${order.id}'),
                subtitle: Text(widget.isCustomer
                    ? 'Chat with rider'
                    : 'Chat with customer'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => _Conversation(
                    order: order.reference,
                    riderId: order.data()['riderId'] as String,
                    uid: widget.uid,
                  ),
                )),
              );
            },
          );
        },
      );
}

class _Conversation extends StatefulWidget {
  const _Conversation(
      {required this.order, required this.riderId, required this.uid});
  final DocumentReference<_Data> order;
  final String riderId;
  final String uid;

  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation> {
  final _composer = TextEditingController();
  late final _order = widget.order.snapshots();
  late final _messages = widget.order
      .collection('chats')
      .doc(widget.riderId)
      .collection('messages');
  late final _history = _messages
      .orderBy('createdAt', descending: true)
      .snapshots(includeMetadataChanges: true);
  bool _sending = false;

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _composer.text.trim();
    if (_sending || text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await _messages.doc().set({
        'senderId': widget.uid,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted && _composer.text.trim() == text) _composer.clear();
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Message could not be sent. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Order #${widget.order.id}')),
        body: SafeArea(
          child: StreamBuilder<DocumentSnapshot<_Data>>(
            stream: _order,
            builder: (context, order) {
              if (!order.hasData && !order.hasError)
                return const Center(child: CircularProgressIndicator());
              final data = order.data?.data();
              if (order.hasError ||
                  data == null ||
                  data['riderId'] != widget.riderId ||
                  (data['customerId'] != widget.uid &&
                      data['riderId'] != widget.uid)) {
                return const Center(
                    child: Text('Chat is unavailable for this delivery.'));
              }
              final canSend =
                  data['status'] == 'assigned' || data['status'] == 'pickedUp';
              return Column(
                children: [
                  Expanded(
                    child: StreamBuilder<QuerySnapshot<_Data>>(
                      stream: _history,
                      builder: (context, history) {
                        if (history.hasError)
                          return const Center(
                              child: Text('Could not load messages.'));
                        if (!history.hasData)
                          return const Center(
                              child: CircularProgressIndicator());
                        final messages = history.data!.docs;
                        if (messages.isEmpty)
                          return const Center(child: Text('No messages yet'));
                        return ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.all(16),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final message = messages[index];
                            final sent =
                                message.data()['senderId'] == widget.uid;
                            final colors = Theme.of(context).colorScheme;
                            return Align(
                              alignment: sent
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                constraints:
                                    const BoxConstraints(maxWidth: 320),
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: sent
                                      ? colors.primaryContainer
                                      : colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(message.data()['text'] as String),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (canSend)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _composer,
                              minLines: 1,
                              maxLines: 3,
                              maxLength: 500,
                              decoration: const InputDecoration(
                                  labelText: 'Message', counterText: ''),
                            ),
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _composer,
                            builder: (context, value, _) => IconButton(
                              tooltip:
                                  _sending ? 'Sending message' : 'Send message',
                              onPressed: _sending || value.text.trim().isEmpty
                                  ? null
                                  : _send,
                              icon: _sending
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.send),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('This delivery chat is closed.')),
                ],
              );
            },
          ),
        ),
      );
}
