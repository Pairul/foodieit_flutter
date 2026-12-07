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
            if (role != 'customer' && role != 'rider' && role != 'admin') {
              return const Center(
                  child:
                      Text('A customer, rider, or admin profile is required.'));
            }
            return _OrderChats(
              key: ValueKey(role),
              uid: widget.uid,
              role: role as String,
              canAccept:
                  profile.data!.data()?['riderApprovalStatus'] == 'approved',
            );
          },
        ),
      );
}

class _OrderChats extends StatefulWidget {
  const _OrderChats({
    super.key,
    required this.uid,
    required this.role,
    required this.canAccept,
  });

  final String uid;
  final String role;
  final bool canAccept;

  @override
  State<_OrderChats> createState() => _OrderChatsState();
}

class _OrderChatsState extends State<_OrderChats> {
  final _collection = FirebaseFirestore.instance.collection('orders');
  late final _orders = switch (widget.role) {
    'admin' => _collection.snapshots(),
    'customer' =>
      _collection.where('customerId', isEqualTo: widget.uid).snapshots(),
    _ => _collection.where('riderId', isEqualTo: widget.uid).snapshots(),
  };
  late final _available =
      _collection.where('riderId', isNull: true).snapshots();
  final _accepting = <String>{};

  void _openChat(DocumentReference<_Data> order, String riderId) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _Conversation(
        order: order,
        riderId: riderId,
        uid: widget.uid,
        monitor: widget.role == 'admin',
      ),
    ));
  }

  Future<void> _accept(QueryDocumentSnapshot<_Data> order) async {
    if (_accepting.contains(order.id)) return;
    setState(() => _accepting.add(order.id));
    final batch = FirebaseFirestore.instance.batch();
    batch.update(order.reference, {
      'riderId': widget.uid,
      'status': 'assigned',
      'revision': FieldValue.increment(1),
    });
    batch.set(
      order.reference
          .collection('chats')
          .doc(widget.uid)
          .collection('messages')
          .doc('accepted'),
      {
        'senderId': 'system',
        'text':
            'Your rider accepted the order. You can chat here about your delivery.',
        'createdAt': FieldValue.serverTimestamp(),
      },
    );
    try {
      await batch.commit();
      if (mounted) _openChat(order.reference, widget.uid);
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Could not accept this order. Check whether it is still available and try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _accepting.remove(order.id));
    }
  }

  int _orderTime(QueryDocumentSnapshot<_Data> order) {
    final timestamp = order.data()['placedAt'] ?? order.data()['createdAt'];
    return timestamp is Timestamp ? timestamp.millisecondsSinceEpoch : 0;
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<_Data>>(
        stream: _orders,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Could not load your deliveries.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final orders = snapshot.data!.docs
              .where((order) => order.data()['riderId'] is String)
              .toList()
            ..sort((a, b) => _orderTime(b).compareTo(_orderTime(a)));
          return ListView(
            children: [
              if (widget.role == 'rider' && widget.canAccept)
                StreamBuilder<QuerySnapshot<_Data>>(
                  stream: _available,
                  builder: (context, available) {
                    if (available.hasError) {
                      return const ListTile(
                          title: Text('Could not load available orders.'));
                    }
                    if (!available.hasData)
                      return const LinearProgressIndicator();
                    final jobs = available.data!.docs.where((order) {
                      final status = order.data()['status'];
                      return (status == 'placed' || status == 'updated') &&
                          order.data()['customerId'] != widget.uid;
                    }).toList()
                      ..sort((a, b) => _orderTime(b).compareTo(_orderTime(a)));
                    return Column(
                      children: [
                        const ListTile(title: Text('Available orders')),
                        if (jobs.isEmpty)
                          const ListTile(
                              subtitle: Text('No orders available.')),
                        for (final order in jobs)
                          ListTile(
                            title: Text('Order #${order.id}'),
                            subtitle: Text(
                                order.data()['restaurantName'] as String? ??
                                    'Delivery'),
                            trailing: FilledButton.tonal(
                              onPressed: _accepting.contains(order.id)
                                  ? null
                                  : () => _accept(order),
                              child: Text(_accepting.contains(order.id)
                                  ? 'Accepting?'
                                  : 'Accept order'),
                            ),
                          ),
                        const Divider(),
                      ],
                    );
                  },
                ),
              if (orders.isEmpty)
                const ListTile(
                    title: Text('Chats appear when a rider accepts an order.')),
              for (final order in orders)
                ListTile(
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text('Order #${order.id}'),
                  subtitle: Text(switch (widget.role) {
                    'admin' => 'Monitor conversation',
                    'customer' => 'Chat with rider',
                    _ => 'Chat with customer',
                  }),
                  onTap: () => _openChat(
                      order.reference, order.data()['riderId'] as String),
                ),
            ],
          );
        },
      );
}

class _Conversation extends StatefulWidget {
  const _Conversation(
      {required this.order,
      required this.riderId,
      required this.uid,
      required this.monitor});
  final DocumentReference<_Data> order;
  final String riderId;
  final String uid;
  final bool monitor;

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
                  (!widget.monitor &&
                      data['customerId'] != widget.uid &&
                      data['riderId'] != widget.uid)) {
                return const Center(
                    child: Text('Chat is unavailable for this delivery.'));
              }
              final canSend = !widget.monitor &&
                  (data['status'] == 'assigned' ||
                      data['status'] == 'pickedUp');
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
                            final sender = message.data()['senderId'];
                            final automated = sender == 'system';
                            final sent = sender == widget.uid;
                            final label = automated
                                ? 'Automatic update'
                                : sender == widget.riderId
                                    ? 'Rider'
                                    : 'Customer';
                            final colors = Theme.of(context).colorScheme;
                            return Align(
                              alignment: automated
                                  ? Alignment.center
                                  : (sent ||
                                          (widget.monitor &&
                                              sender == widget.riderId))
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
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (automated || widget.monitor)
                                      Text(label,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall),
                                    Text(message.data()['text'] as String),
                                  ],
                                ),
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
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(widget.monitor
                          ? 'Read-only monitoring'
                          : 'This delivery chat is closed.'),
                    ),
                ],
              );
            },
          ),
        ),
      );
}
