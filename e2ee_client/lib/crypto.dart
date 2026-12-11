import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:libsignal/libsignal.dart';

/// 单个用户的加密会话管理：生成密钥、上传公钥包、建会话、加解密。
///
/// 用 InMemory store —— 命令行验证够用；真实客户端必须换成持久化 store。
class CryptoSession {
  CryptoSession(String username) {
    localAddress = ProtocolAddress(name: username, deviceId: 1);
    registrationId = 1 + Random.secure().nextInt(16383);
    identity = IdentityKeyPair.generate();
    sessionStore = InMemorySessionStore();
    preKeyStore = InMemoryPreKeyStore();
    signedPreKeyStore = InMemorySignedPreKeyStore();
    kyberPreKeyStore = InMemoryKyberPreKeyStore();
    identityStore = InMemoryIdentityKeyStore(identity, registrationId);
  }

  late final ProtocolAddress localAddress;
  late final int registrationId;
  late final IdentityKeyPair identity;
  late final InMemorySessionStore sessionStore;
  late final InMemoryIdentityKeyStore identityStore;
  late final InMemoryPreKeyStore preKeyStore;
  late final InMemorySignedPreKeyStore signedPreKeyStore;
  late final InMemoryKyberPreKeyStore kyberPreKeyStore;

  final Map<String, SessionCipher> _ciphers = {};
  final Set<String> _sessions = {};

  /// 生成身份钥 + 一次性/签名/Kyber 预钥，返回可上传的公钥包 JSON。
  Future<Map<String, dynamic>> generateBundle() async {
    const preKeyId = 1;
    const signedPreKeyId = 1;
    const kyberPreKeyId = 1;

    final preKeyPrivate = PrivateKey.generate();
    final preKeyPublic = preKeyPrivate.getPublicKey();
    await preKeyStore.storePreKey(
      preKeyId,
      PreKeyRecord(id: preKeyId, publicKey: preKeyPublic, privateKey: preKeyPrivate),
    );

    final signedPrivate = PrivateKey.generate();
    final signedPublic = signedPrivate.getPublicKey();
    final signedSig = identity.sign(message: signedPublic.serialize().toList());
    final ts = BigInt.from(DateTime.now().millisecondsSinceEpoch);
    await signedPreKeyStore.storeSignedPreKey(
      signedPreKeyId,
      SignedPreKeyRecord(
        id: signedPreKeyId,
        publicKey: signedPublic,
        privateKey: signedPrivate,
        signature: signedSig.toList(),
        timestamp: ts,
      ),
    );

    final kyberPair = KyberKeyPair.generate();
    final kyberPublic = kyberPair.getPublicKey();
    final kyberSig = identity.sign(message: kyberPublic.serialize().toList());
    await kyberPreKeyStore.storeKyberPreKey(
      kyberPreKeyId,
      KyberPreKeyRecord.create(
        id: kyberPreKeyId,
        keyPair: kyberPair,
        signature: kyberSig.toList(),
        timestamp: ts,
      ),
    );

    return {
      'registration_id': registrationId,
      'device_id': 1,
      'identity_pub': base64Encode(identity.publicKey),
      'signed_prekey_id': signedPreKeyId,
      'signed_prekey_pub': base64Encode(signedPublic.serialize()),
      'signed_prekey_sig': base64Encode(signedSig.toList()),
      'prekey_id': preKeyId,
      'prekey_pub': base64Encode(preKeyPublic.serialize()),
      'kyber_prekey_id': kyberPreKeyId,
      'kyber_prekey_pub': base64Encode(kyberPublic.serialize()),
      'kyber_prekey_sig': base64Encode(kyberSig.toList()),
    };
  }

  SessionCipher _cipherFor(String peer) {
    return _ciphers.putIfAbsent(
      peer,
      () => SessionCipher(
        localAddress: localAddress,
        sessionStore: sessionStore,
        identityKeyStore: identityStore,
        preKeyStore: preKeyStore,
        signedPreKeyStore: signedPreKeyStore,
        kyberPreKeyStore: kyberPreKeyStore,
      ),
    );
  }

  bool hasSession(String peer) => _sessions.contains(peer);

  /// 用对方公钥包建立会话（X3DH/PQXDH）。
  Future<void> establishSession(String peer, Map<String, dynamic> bundle) async {
    final pb = PreKeyBundle(
      registrationId: bundle['registration_id'] as int,
      deviceId: bundle['device_id'] as int,
      preKeyId: bundle['prekey_id'] as int,
      preKeyPublic: base64Decode(bundle['prekey_pub'] as String),
      signedPreKeyId: bundle['signed_prekey_id'] as int,
      signedPreKeyPublic: base64Decode(bundle['signed_prekey_pub'] as String),
      signedPreKeySignature: base64Decode(bundle['signed_prekey_sig'] as String),
      identityKey: base64Decode(bundle['identity_pub'] as String),
      kyberPreKeyId: bundle['kyber_prekey_id'] as int,
      kyberPreKeyPublic: base64Decode(bundle['kyber_prekey_pub'] as String),
      kyberPreKeySignature: base64Decode(bundle['kyber_prekey_sig'] as String),
    );
    final builder = SessionBuilder(
      localAddress: localAddress,
      sessionStore: sessionStore,
      identityKeyStore: identityStore,
    );
    await builder.processPreKeyBundle(
      ProtocolAddress(name: peer, deviceId: 1),
      pb,
    );
    _sessions.add(peer);
  }

  /// 加密，返回 base64([消息类型 1 字节][密文])。
  Future<String> encrypt(String peer, String plaintext) async {
    final cipher = _cipherFor(peer);
    final msg = await cipher.encrypt(
      ProtocolAddress(name: peer, deviceId: 1),
      Uint8List.fromList(utf8.encode(plaintext)),
    );
    final full = Uint8List(msg.ciphertext.length + 1);
    full[0] = msg.type.value;
    full.setRange(1, full.length, msg.ciphertext);
    return base64Encode(full);
  }

  /// 解密 base64 编码的密文。
  Future<String> decrypt(String peer, String encoded) async {
    final cipher = _cipherFor(peer);
    final bytes = base64Decode(encoded);
    final msgType = bytes[0];
    final ct = Uint8List.fromList(bytes.sublist(1));
    final cm = CiphertextMessage.fromRaw(messageType: msgType, ciphertext: ct);
    final plaintext = await cipher.decrypt(
      ProtocolAddress(name: peer, deviceId: 1),
      cm,
    );
    return utf8.decode(plaintext);
  }
}
