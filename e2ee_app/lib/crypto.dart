import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:libsignal/libsignal.dart';

import 'stores.dart';

/// 身份钥变化异常：携带对方新公钥包，供上层弹安全码核对后决定接受。
class IdentityChangedException implements Exception {
  IdentityChangedException(this.peer, this.bundle);

  final String peer;
  final Map<String, dynamic> bundle;

  @override
  String toString() => 'IdentityChangedException($peer)';
}

/// 单用户加密会话管理：身份钥持久化、预钥生成、建会话、加解密。
class CryptoSession {
  CryptoSession._(
    this.username,
    this.localAddress,
    this.registrationId,
    this.identity,
    this.sessionStore,
    this.identityStore,
    this.preKeyStore,
    this.signedPreKeyStore,
    this.kyberPreKeyStore,
  );

  final String username;
  final ProtocolAddress localAddress;
  final int registrationId;
  final IdentityKeyPair identity;
  final SecSessionStore sessionStore;
  final SecIdentityKeyStore identityStore;
  final SecPreKeyStore preKeyStore;
  final SecSignedPreKeyStore signedPreKeyStore;
  final SecKyberPreKeyStore kyberPreKeyStore;

  final Map<String, SessionCipher> _ciphers = {};

  /// 加载已持久化的身份钥，或首次生成。
  static Future<CryptoSession> create(String username) async {
    final identityStore = SecIdentityKeyStore(username);
    final sessionStore = SecSessionStore(username);
    final preKeyStore = SecPreKeyStore(username);
    final signedPreKeyStore = SecSignedPreKeyStore(username);
    final kyberPreKeyStore = SecKyberPreKeyStore(username);

    var identity = await identityStore.tryLoadIdentity();
    var registrationId = await identityStore.getLocalRegistrationId();
    if (identity == null) {
      identity = IdentityKeyPair.generate();
      registrationId = 1 + Random.secure().nextInt(16383);
      await identityStore.initIdentity(identity, registrationId);
    }

    return CryptoSession._(
      username,
      ProtocolAddress(name: username, deviceId: 1),
      registrationId,
      identity,
      sessionStore,
      identityStore,
      preKeyStore,
      signedPreKeyStore,
      kyberPreKeyStore,
    );
  }

  /// 生成（或覆盖）预钥并返回可上传的公钥包 JSON。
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
      'signed_prekey_sig': base64Encode(signedSig),
      'prekey_id': preKeyId,
      'prekey_pub': base64Encode(preKeyPublic.serialize()),
      'kyber_prekey_id': kyberPreKeyId,
      'kyber_prekey_pub': base64Encode(kyberPublic.serialize()),
      'kyber_prekey_sig': base64Encode(kyberSig),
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

  /// 是否已与 peer 建立会话（基于持久化状态）。
  Future<bool> hasSession(String peer) async =>
      sessionStore.containsSession(ProtocolAddress(name: peer, deviceId: 1));

  /// 校验对方公钥包中的身份钥是否与已存的一致。
  ///
  /// 返回 true（一致）或 false（变化，需核对安全码）。
  Future<bool> verifyIdentity(String peer, Map<String, dynamic> bundle) async {
    final address = ProtocolAddress(name: peer, deviceId: 1);
    final existing = await identityStore.getIdentity(address);
    if (existing == null) return true; // 首次，无旧钥
    final incoming = PublicKey.deserialize(
      bytes: base64Decode(bundle['identity_pub'] as String),
    );
    return existing.equals(other: incoming);
  }

  /// 用对方公钥包建立会话（X3DH/PQXDH）。
  ///
  /// 若对方身份钥与已存的不同，抛 [IdentityChangedException]（此时不写入任何状态）。
  Future<void> establishSession(String peer, Map<String, dynamic> bundle) async {
    final pb = _buildBundle(bundle);
    final builder = SessionBuilder(
      localAddress: localAddress,
      sessionStore: sessionStore,
      identityKeyStore: identityStore,
    );
    try {
      await builder.processPreKeyBundle(ProtocolAddress(name: peer, deviceId: 1), pb);
    } on LibSignalException catch (e) {
      if (e.code == LibSignalErrorCode.untrustedIdentity) {
        throw IdentityChangedException(peer, bundle);
      }
      rethrow;
    }
  }

  PreKeyBundle _buildBundle(Map<String, dynamic> bundle) {
    return PreKeyBundle(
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
  }

  /// 用户核对安全码后，接受对方新身份钥并重建会话。
  Future<void> acceptIdentityChange(
    String peer,
    Map<String, dynamic> bundle,
  ) async {
    final address = ProtocolAddress(name: peer, deviceId: 1);
    // 1. 删除旧会话（旧钥的 ratchet 状态已无意义）
    await sessionStore.deleteSession(address);
    // 2. 用新公钥覆盖保存身份钥
    final newIdentity = PublicKey.deserialize(
      bytes: base64Decode(bundle['identity_pub'] as String),
    );
    await identityStore.saveIdentity(address, newIdentity);
    // 3. 重建会话
    final builder = SessionBuilder(
      localAddress: localAddress,
      sessionStore: sessionStore,
      identityKeyStore: identityStore,
    );
    await builder.processPreKeyBundle(address, _buildBundle(bundle));
  }

  /// 计算与 [peer] 新身份钥的安全码（用于变化时展示给用户核对）。
  Future<String> safetyNumberWithKey(String peer, PublicKey peerIdentity) async {
    final fp = Fingerprint(
      iterations: 5200,
      version: 2,
      localIdentifier: Uint8List.fromList(utf8.encode(username)),
      localPublicKey: identity.publicKey,
      remoteIdentifier: Uint8List.fromList(utf8.encode(peer)),
      remotePublicKey: peerIdentity.serialize(),
    );
    return fp.displayString();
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
