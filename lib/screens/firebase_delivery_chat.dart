import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
                        const _ChatSectionTitle('Available orders'),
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
                                  ? 'Accepting…'
                                  : 'Accept order'),
                            ),
                          ),
                        const SizedBox(height: 16),
                      ],
                    );
                  },
                ),
              if (orders.isNotEmpty)
                _ChatSectionTitle(
                    widget.role == 'admin' ? 'Conversations' : 'Your chats'),
              if (orders.isEmpty)
                const _ChatEmpty(
                  icon: Icons.forum_outlined,
                  title: 'No delivery chats yet',
                  detail: 'Chats appear when a rider accepts an order.',
                ),
              for (final order in orders)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    leading: const _ChatAvatar(Icons.delivery_dining),
                    title: Text(
                      order.data()['restaurantName'] is String
                          ? order.data()['restaurantName'] as String
                          : 'Order #${order.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                        'Order #${order.id} · ${_statusLabel(order.data()['status'])}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openChat(
                        order.reference, order.data()['riderId'] as String),
                  ),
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
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(
            children: [
              _ChatAvatar(widget.monitor
                  ? Icons.visibility_outlined
                  : Icons.forum_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        widget.monitor
                            ? 'Monitor conversation'
                            : 'Delivery chat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text('Order #${widget.order.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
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
                  _OrderChatHeader(
                    name: data['restaurantName'] as String?,
                    status: _statusLabel(data['status']),
                  ),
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
                          return const Center(
                            child: _ChatEmpty(
                              icon: Icons.chat_bubble_outline,
                              title: 'No messages yet',
                              detail:
                                  'Messages for this delivery will appear here.',
                            ),
                          );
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
                            final timestamp = message.data()['createdAt'];
                            final time = timestamp is Timestamp
                                ? MaterialLocalizations.of(context)
                                    .formatTimeOfDay(
                                    TimeOfDay.fromDateTime(
                                        timestamp.toDate().toLocal()),
                                    alwaysUse24HourFormat:
                                        MediaQuery.alwaysUse24HourFormatOf(
                                            context),
                                  )
                                : null;
                            return _MessageBubble(
                              text: message.data()['text'] as String,
                              label: label,
                              outgoing: sent ||
                                  (widget.monitor && sender == widget.riderId),
                              automated: automated,
                              time: message.metadata.hasPendingWrites
                                  ? 'Sending…'
                                  : time,
                            );
                          },
                        );
                      },
                    ),
                  ),
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: canSend
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _composer,
                                    minLines: 1,
                                    maxLines: 4,
                                    maxLength: 500,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    decoration: InputDecoration(
                                      labelText: 'Message about this order',
                                      counterText: '',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _composer,
                                  builder: (context, value, _) =>
                                      IconButton.filled(
                                    tooltip: _sending
                                        ? 'Sending message'
                                        : 'Send message',
                                    onPressed:
                                        _sending || value.text.trim().isEmpty
                                            ? null
                                            : _send,
                                    icon: _sending
                                        ? const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : const Icon(Icons.send_rounded),
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.lock_outline, size: 18),
                                const SizedBox(width: 8),
                                Flexible(
                                    child: Text(widget.monitor
                                        ? 'Read-only monitoring'
                                        : 'This delivery chat is closed.')),
                              ],
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
}

String _statusLabel(Object? status) => switch (status) {
      'assigned' => 'Rider assigned',
      'pickedUp' => 'On the way',
      'delivered' => 'Delivered',
      'cancelled' => 'Cancelled',
      _ => 'Delivery',
    };

class _ChatSectionTitle extends StatelessWidget {
  const _ChatSectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      );
}

class _ChatAvatar extends StatelessWidget {
  const _ChatAvatar(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        backgroundColor: FoodieitTheme.primaryLight,
        foregroundColor: FoodieitTheme.primaryDark,
        child: Icon(icon, size: 20),
      );
}

class _ChatEmpty extends StatelessWidget {
  const _ChatEmpty(
      {required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ChatAvatar(icon),
            const SizedBox(height: 12),
            Text(title,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(detail, textAlign: TextAlign.center),
          ],
        ),
      );
}

class _OrderChatHeader extends StatelessWidget {
  const _OrderChatHeader({required this.name, required this.status});
  final String? name;
  final String status;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: FoodieitTheme.primaryLight,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          name == null || name!.isEmpty ? status : '$name · $status',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: FoodieitTheme.primaryDark,
              ),
        ),
      );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.text,
    required this.label,
    required this.outgoing,
    required this.automated,
    required this.time,
  });

  final String text;
  final String label;
  final bool outgoing;
  final bool automated;
  final String? time;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final typography = Theme.of(context).textTheme;
    final foreground =
        outgoing || automated ? FoodieitTheme.primaryDark : colors.onSurface;
    return FractionallySizedBox(
      alignment: automated
          ? Alignment.center
          : outgoing
              ? Alignment.centerRight
              : Alignment.centerLeft,
      widthFactor: automated ? 0.95 : 0.84,
      child: Align(
        alignment: automated
            ? Alignment.center
            : outgoing
                ? Alignment.centerRight
                : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: automated
                ? FoodieitTheme.warningBg
                : outgoing
                    ? FoodieitTheme.primaryLight
                    : colors.surface,
            border: outgoing || automated
                ? null
                : Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(automated || outgoing ? 18 : 5),
              bottomRight: Radius.circular(automated || !outgoing ? 18 : 5),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: automated
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: typography.labelMedium?.copyWith(
                      color: foreground, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(text,
                  textAlign: automated ? TextAlign.center : TextAlign.start,
                  style:
                      typography.bodyMedium?.copyWith(color: colors.onSurface)),
              if (time != null) ...[
                const SizedBox(height: 5),
                Text(time!,
                    style: typography.labelSmall
                        ?.copyWith(color: colors.onSurfaceVariant)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
