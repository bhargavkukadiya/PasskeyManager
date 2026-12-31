import XCTest
import Foundation
#if os(iOS) || os(macOS) || os(visionOS)
import AuthenticationServices
#endif
@testable import PasskeyManager

final class PasskeyManagerTests: XCTestCase {

    // MARK: - Base64URL Tests

    func testBase64URLRoundtrip() {
        let testStrings = [
            "",
            "f",
            "fo",
            "foo",
            "foob",
            "fooba",
            "foobar",
            "Hello, WebAuthn! 🚀",
            "{\"challenge\":\"dGVzdA\",\"origin\":\"https://example.com\"}"
        ]

        for string in testStrings {
            let originalData = Data(string.utf8)
            let encoded = Base64URL.encode(originalData)

            // Must not contain standard base64 characters +, /, or =
            XCTAssertFalse(encoded.contains("+"))
            XCTAssertFalse(encoded.contains("/"))
            XCTAssertFalse(encoded.contains("="))

            let decodedData = Base64URL.decode(encoded)
            XCTAssertEqual(decodedData, originalData)
        }
    }

    func testBase64URLSafeCharacters() {
        // 0xfb, 0xff, 0xbf in standard Base64 is "+/+/".
        // In Base64URL without padding it should be "-_-_".
        let bytes: [UInt8] = [0xfb, 0xff, 0xbf]
        let data = Data(bytes)
        let encoded = Base64URL.encode(data)
        XCTAssertEqual(encoded, "-_-_")

        let decoded = Base64URL.decode(encoded)
        XCTAssertEqual(decoded, data)
    }

    func testBase64URLPaddingLengths() {
        // Length mod 4 == 3 -> needs 1 '=' padding character
        let data2Bytes = Data([0x61, 0x62]) // "ab" -> standard base64 "YWI=" -> base64url "YWI"
        XCTAssertEqual(Base64URL.encode(data2Bytes), "YWI")
        XCTAssertEqual(Base64URL.decode("YWI"), data2Bytes)

        // Length mod 4 == 2 -> needs 2 '=' padding characters
        let data1Byte = Data([0x61]) // "a" -> standard base64 "YQ==" -> base64url "YQ"
        XCTAssertEqual(Base64URL.encode(data1Byte), "YQ")
        XCTAssertEqual(Base64URL.decode("YQ"), data1Byte)

        // Invalid length mod 4 == 1
        XCTAssertNil(Base64URL.decode("A"))
    }

    func testBase64URLAcceptsOptionalPadding() {
        XCTAssertEqual(Base64URL.decode("YQ=="), Data([0x61]))
        XCTAssertEqual(Base64URL.decode("YQ="), Data([0x61]))
        XCTAssertEqual(Base64URL.decode("YWI="), Data([0x61, 0x62]))
    }

    func testBase64URLRejectsStandardAlphabetAndInvalidCharacters() {
        // Standard Base64 for [0xfb, 0xff, 0xbf]; Base64URL would be "-_-_".
        XCTAssertNil(Base64URL.decode("+/+/"))
        XCTAssertNil(Base64URL.decode("YW I"))
        XCTAssertNil(Base64URL.decode("YQ!"))
        XCTAssertNil(Base64URL.decode("Y=Q"))
        XCTAssertNil(Base64URL.decode("YQ=Q"))
    }

    func testBase64URLRejectsSurplusPadding() {
        for string in ["=", "==", "===", "====", "YQ===", "YWI==", "YWJj=", "YWJj==", "YWJj===="] {
            XCTAssertNil(Base64URL.decode(string), "Expected nil for \(string)")
        }
    }

    // MARK: - Result Models Tests

    func testRegistrationResultProperties() {
        let credID = Data([0x01, 0x02, 0x03, 0x04])
        let attestation = Data([0xAA, 0xBB, 0xCC])
        let clientJSONString = "{\"type\":\"webauthn.create\",\"challenge\":\"dGVzdA\"}"
        let clientDataJSON = Data(clientJSONString.utf8)

        let result = PasskeyRegistrationResult(
            credentialID: credID,
            rawAttestationObject: attestation,
            rawClientDataJSON: clientDataJSON
        )

        XCTAssertEqual(result.credentialIDBase64URL, Base64URL.encode(credID))
        XCTAssertEqual(result.rawAttestationObjectBase64URL, Base64URL.encode(attestation))
        XCTAssertEqual(result.rawClientDataJSONBase64URL, Base64URL.encode(clientDataJSON))
        XCTAssertEqual(result.clientDataJSONString, clientJSONString)
    }

    func testAssertionResultProperties() {
        let credID = Data([0x10, 0x20, 0x30])
        let authData = Data([0x40, 0x50, 0x60, 0x70])
        let sig = Data([0x80, 0x90, 0xA0])
        let userID = Data([0xB0, 0xC0])
        let clientJSONString = "{\"type\":\"webauthn.get\",\"challenge\":\"dGVzdA\"}"
        let clientDataJSON = Data(clientJSONString.utf8)

        let resultWithUser = PasskeyAssertionResult(
            credentialID: credID,
            rawAuthenticatorData: authData,
            signature: sig,
            userID: userID,
            rawClientDataJSON: clientDataJSON
        )

        XCTAssertEqual(resultWithUser.credentialIDBase64URL, Base64URL.encode(credID))
        XCTAssertEqual(resultWithUser.rawAuthenticatorDataBase64URL, Base64URL.encode(authData))
        XCTAssertEqual(resultWithUser.signatureBase64URL, Base64URL.encode(sig))
        XCTAssertEqual(resultWithUser.userIDBase64URL, Base64URL.encode(userID))
        XCTAssertEqual(resultWithUser.rawClientDataJSONBase64URL, Base64URL.encode(clientDataJSON))
        XCTAssertEqual(resultWithUser.clientDataJSONString, clientJSONString)

        let resultWithoutUser = PasskeyAssertionResult(
            credentialID: credID,
            rawAuthenticatorData: authData,
            signature: sig,
            userID: nil,
            rawClientDataJSON: clientDataJSON
        )
        XCTAssertNil(resultWithoutUser.userIDBase64URL)
    }

    // MARK: - Errors Tests

    func testErrorDescriptions() {
        XCTAssertEqual(PasskeyError.cancelled.errorDescription, "The passkey request was cancelled.")
        XCTAssertEqual(PasskeyError.noCredentialsAvailable.errorDescription, "The passkey request couldn't be handled.")
        XCTAssertEqual(PasskeyError.unexpectedCredentialType.errorDescription, "The authorization returned an unexpected credential type.")
        XCTAssertEqual(PasskeyError.missingAttestationObject.errorDescription, "The registration response was missing its attestation object.")
        XCTAssertEqual(PasskeyError.credentialAlreadyRegistered.errorDescription, "A passkey for this account already exists.")
        XCTAssertEqual(PasskeyError.invalidChallenge.errorDescription, "The server challenge could not be decoded.")
        XCTAssertEqual(PasskeyError.invalidUserID.errorDescription, "The user identifier could not be decoded.")
        XCTAssertEqual(PasskeyError.invalidCredentialID.errorDescription, "A credential identifier could not be decoded.")

        let underlying = URLError(.timedOut)
        XCTAssertEqual(PasskeyError.underlying(underlying).errorDescription, underlying.localizedDescription)
    }

    // Everything from here to the capability tests needs `PasskeyManager`,
    // which doesn't exist on tvOS and watchOS.
    #if os(iOS) || os(macOS) || os(visionOS)

    // MARK: - Error Mapping Tests

    private func mapped(_ code: ASAuthorizationError.Code) -> PasskeyError {
        PasskeyAuthorizationCoordinator.mapError(ASAuthorizationError(code))
    }

    func testCanceledMapsToCancelled() {
        guard case .cancelled = mapped(.canceled) else {
            return XCTFail("Expected .cancelled")
        }
    }

    func testNotHandledMapsToNoCredentialsAvailable() {
        guard case .noCredentialsAvailable = mapped(.notHandled) else {
            return XCTFail("Expected .noCredentialsAvailable")
        }
    }

    func testOtherAuthorizationErrorsKeepTheirCode() {
        for code: ASAuthorizationError.Code in [.failed, .invalidResponse, .notInteractive, .unknown] {
            guard case .underlying(let error as ASAuthorizationError) = mapped(code) else {
                XCTFail("Expected .underlying(ASAuthorizationError) for \(code)")
                continue
            }
            XCTAssertEqual(error.code, code)
        }
    }

    func testMatchedExcludedCredentialMapsToCredentialAlreadyRegistered() throws {
        guard #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) else {
            throw XCTSkip("matchedExcludedCredential requires iOS 18 / macOS 15 / visionOS 2")
        }
        guard case .credentialAlreadyRegistered = mapped(.matchedExcludedCredential) else {
            return XCTFail("Expected .credentialAlreadyRegistered")
        }
    }

    func testNonAuthorizationErrorsArePreserved() {
        let error = URLError(.notConnectedToInternet)
        guard case .underlying(let underlying as URLError) = PasskeyAuthorizationCoordinator.mapError(error) else {
            return XCTFail("Expected .underlying(URLError)")
        }
        XCTAssertEqual(underlying.code, .notConnectedToInternet)
    }

    // MARK: - Coordinator Tests

    @MainActor
    private func makeController() -> ASAuthorizationController {
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: "example.com")
        let request = provider.createCredentialAssertionRequest(challenge: Data(count: 32))
        return ASAuthorizationController(authorizationRequests: [request])
    }

    @MainActor
    func testCoordinatorResumesOnceWithMappedError() async {
        let controller = makeController()
        let coordinator = PasskeyAuthorizationCoordinator(anchor: ASPresentationAnchor())

        do {
            _ = try await coordinator.perform(on: controller) {
                coordinator.authorizationController(
                    controller: controller,
                    didCompleteWithError: ASAuthorizationError(.canceled)
                )
                // A second callback must be ignored rather than resuming the continuation twice.
                coordinator.authorizationController(
                    controller: controller,
                    didCompleteWithError: ASAuthorizationError(.failed)
                )
            }
            XCTFail("Expected an error")
        } catch PasskeyError.cancelled {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testCoordinatorThrowsCancellationErrorWhenCancelledMidRequest() async {
        let controller = makeController()
        let coordinator = PasskeyAuthorizationCoordinator(anchor: ASPresentationAnchor())
        var started = false

        let task = Task { @MainActor in
            // `start` never triggers a delegate callback, so only cancellation can end this.
            try await coordinator.perform(on: controller) { started = true }
        }
        while !started {
            await Task.yield()
        }
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testCoordinatorThrowsCancellationErrorWhenCallbackBeatsCancellationHop() async {
        let controller = makeController()
        let coordinator = PasskeyAuthorizationCoordinator(anchor: ASPresentationAnchor())
        var started = false

        let task = Task { @MainActor in
            try await coordinator.perform(on: controller) { started = true }
        }
        while !started {
            await Task.yield()
        }
        // Cancel, then deliver a callback before the cancellation handler's
        // main-actor hop gets a chance to run.
        task.cancel()
        coordinator.authorizationController(
            controller: controller,
            didCompleteWithError: ASAuthorizationError(.canceled)
        )

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testCoordinatorDoesNotStartWhenAlreadyCancelled() async {
        let controller = makeController()
        let coordinator = PasskeyAuthorizationCoordinator(anchor: ASPresentationAnchor())
        var started = false

        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await coordinator.perform(on: controller) { started = true }
        }

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            XCTAssertFalse(started)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Base64URL String Overload Tests

    /// Runs `operation` in an already-cancelled Task and returns what it throws.
    /// Input is decoded before cancellation is checked, so a decoding error
    /// still surfaces, while input that decodes stops at `CancellationError`
    /// before any system request is made.
    @MainActor
    private func errorWithoutStartingRequest(
        _ operation: @escaping @MainActor () async throws -> Void
    ) async -> (any Error)? {
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            try await operation()
        }
        do {
            try await task.value
            return nil
        } catch {
            return error
        }
    }

    @MainActor
    private func signInError(challenge: String = "YQ", allowedIDs: [String] = []) async -> (any Error)? {
        await errorWithoutStartingRequest {
            _ = try await PasskeyManager.shared.signIn(
                relyingPartyIdentifier: "example.com",
                challengeBase64URL: challenge,
                allowedCredentialIDsBase64URL: allowedIDs,
                anchor: ASPresentationAnchor()
            )
        }
    }

    @MainActor
    private func registerError(
        challenge: String = "YQ",
        userID: String = "YQ",
        excludedIDs: [String] = []
    ) async -> (any Error)? {
        await errorWithoutStartingRequest {
            _ = try await PasskeyManager.shared.register(
                relyingPartyIdentifier: "example.com",
                userName: "user",
                userIDBase64URL: userID,
                challengeBase64URL: challenge,
                excludedCredentialIDsBase64URL: excludedIDs,
                anchor: ASPresentationAnchor()
            )
        }
    }

    /// Malformed input, plus the empty string, which decodes to no bytes and
    /// is never a usable challenge or identifier.
    private let unusableStrings = ["A", "+/+/", "==", ""]

    @MainActor
    func testStringOverloadsRejectUnusableChallenge() async {
        for string in unusableStrings {
            let signIn = await signInError(challenge: string)
            guard case PasskeyError.invalidChallenge? = signIn else {
                XCTFail("signIn, \"\(string)\": got \(String(describing: signIn))")
                continue
            }
            let register = await registerError(challenge: string)
            guard case PasskeyError.invalidChallenge? = register else {
                XCTFail("register, \"\(string)\": got \(String(describing: register))")
                continue
            }
        }
    }

    @MainActor
    func testStringOverloadRejectsUnusableUserID() async {
        for string in unusableStrings {
            let error = await registerError(userID: string)
            guard case PasskeyError.invalidUserID? = error else {
                XCTFail("\"\(string)\": got \(String(describing: error))")
                continue
            }
        }
    }

    @MainActor
    func testStringOverloadsRejectUnusableCredentialIDs() async {
        for string in unusableStrings {
            let signIn = await signInError(allowedIDs: ["YQ", string])
            guard case PasskeyError.invalidCredentialID? = signIn else {
                XCTFail("signIn, \"\(string)\": got \(String(describing: signIn))")
                continue
            }
            let register = await registerError(excludedIDs: ["YQ", string])
            guard case PasskeyError.invalidCredentialID? = register else {
                XCTFail("register, \"\(string)\": got \(String(describing: register))")
                continue
            }
        }
    }

    @MainActor
    func testStringOverloadsAcceptValidInput() async {
        let signIn = await signInError(allowedIDs: ["YQ", "YWI="])
        XCTAssertTrue(signIn is CancellationError, "got \(String(describing: signIn))")
        let register = await registerError(excludedIDs: ["YQ", "YWI="])
        XCTAssertTrue(register is CancellationError, "got \(String(describing: register))")
    }

    #if (os(iOS) && !targetEnvironment(macCatalyst)) || os(visionOS)
    @MainActor
    func testAutoFillStringOverloadRejectsUnusableChallenge() async {
        for string in unusableStrings {
            let error = await errorWithoutStartingRequest {
                _ = try await PasskeyManager.shared.beginAutoFillAssistedSignIn(
                    relyingPartyIdentifier: "example.com",
                    challengeBase64URL: string,
                    anchor: ASPresentationAnchor()
                )
            }
            guard case PasskeyError.invalidChallenge? = error else {
                XCTFail("\"\(string)\": got \(String(describing: error))")
                continue
            }
        }
    }
    #endif

    // MARK: - Request Tests

    /// Records the controllers a `PasskeyManager` starts instead of handing
    /// them to the system, so a test decides when each request finishes.
    @MainActor
    private final class RequestRecorder {
        private(set) var modal: [ASAuthorizationController] = []
        private(set) var modalOptions: [ASAuthorizationController.RequestOptions] = []
        private(set) var autoFill: [ASAuthorizationController] = []

        func makeManager() -> PasskeyManager {
            var starter = PasskeyRequestStarter.system
            starter.modal = { controller, options in
                self.modal.append(controller)
                self.modalOptions.append(options)
            }
            #if (os(iOS) && !targetEnvironment(macCatalyst)) || os(visionOS)
            starter.autoFill = { controller in self.autoFill.append(controller) }
            // The system answers a cancelled request with a `.canceled` failure.
            starter.cancelAutoFill = { controller in
                controller.delegate?.authorizationController?(
                    controller: controller,
                    didCompleteWithError: ASAuthorizationError(.canceled)
                )
            }
            #endif
            return PasskeyManager(starter: starter)
        }
    }

    /// Delivers the failure the system reports when the user dismisses a request.
    @MainActor
    private func dismiss(_ controller: ASAuthorizationController) {
        controller.delegate?.authorizationController?(
            controller: controller,
            didCompleteWithError: ASAuthorizationError(.canceled)
        )
    }

    @MainActor
    private func waitUntil(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<10_000 where !condition() {
            await Task.yield()
        }
        XCTAssertTrue(condition(), "Timed out", file: file, line: line)
    }

    @MainActor
    private func startSignIn(
        _ manager: PasskeyManager,
        userVerification: ASAuthorizationPublicKeyCredentialUserVerificationPreference = .preferred
    ) -> Task<PasskeyAssertionResult, any Error> {
        Task { @MainActor in
            try await manager.signIn(
                relyingPartyIdentifier: "example.com",
                challengeBase64URL: "YQ",
                userVerification: userVerification,
                anchor: ASPresentationAnchor()
            )
        }
    }

    /// Expects `task` to end with `.cancelled`. A task that never ends is
    /// cancelled after a few seconds, so a regression fails instead of hanging.
    @MainActor
    private func assertCancelled<Success: Sendable>(
        _ task: Task<Success, any Error>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let watchdog = Task {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            task.cancel()
        }
        defer { watchdog.cancel() }
        do {
            _ = try await task.value
            XCTFail("Expected .cancelled", file: file, line: line)
        } catch PasskeyError.cancelled {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    @MainActor
    private func assertionRequest(
        in controller: ASAuthorizationController?
    ) -> ASAuthorizationPlatformPublicKeyCredentialAssertionRequest? {
        controller?.authorizationRequests.first as? ASAuthorizationPlatformPublicKeyCredentialAssertionRequest
    }

    @MainActor
    func testSignInPassesAllowedCredentialIDsToRequest() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let signIn = Task { @MainActor in
            try await manager.signIn(
                relyingPartyIdentifier: "example.com",
                challengeBase64URL: "YQ",
                allowedCredentialIDsBase64URL: ["YWI", "YWJj"],
                anchor: ASPresentationAnchor()
            )
        }
        await waitUntil { !recorder.modal.isEmpty }

        XCTAssertEqual(
            assertionRequest(in: recorder.modal.first)?.allowedCredentials.map(\.credentialID),
            [Data("ab".utf8), Data("abc".utf8)]
        )

        recorder.modal.forEach(dismiss)
        await assertCancelled(signIn)
    }

    @MainActor
    func testSignInPassesImmediatelyAvailablePreferenceToRequest() async {
        for (preferred, options) in [
            (true, ASAuthorizationController.RequestOptions.preferImmediatelyAvailableCredentials),
            (false, [])
        ] {
            let recorder = RequestRecorder()
            let manager = recorder.makeManager()
            let signIn = Task { @MainActor in
                try await manager.signIn(
                    relyingPartyIdentifier: "example.com",
                    challengeBase64URL: "YQ",
                    anchor: ASPresentationAnchor(),
                    preferImmediatelyAvailableCredentials: preferred
                )
            }
            await waitUntil { !recorder.modal.isEmpty }

            XCTAssertEqual(recorder.modalOptions, [options])

            recorder.modal.forEach(dismiss)
            await assertCancelled(signIn)
        }
    }

    @MainActor
    func testRegisterPassesEveryOptionToRequest() async throws {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let register = Task { @MainActor in
            try await manager.register(
                relyingPartyIdentifier: "example.com",
                userName: "user",
                userIDBase64URL: "YWI",
                challengeBase64URL: "YQ",
                userVerification: .required,
                attestation: .direct,
                excludedCredentialIDsBase64URL: ["YWJj"],
                anchor: ASPresentationAnchor()
            )
        }
        await waitUntil { !recorder.modal.isEmpty }

        let request = recorder.modal.first?.authorizationRequests.first
            as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest
        XCTAssertEqual(request?.name, "user")
        XCTAssertEqual(request?.userID, Data("ab".utf8))
        XCTAssertEqual(request?.challenge, Data("a".utf8))
        XCTAssertEqual(request?.userVerificationPreference, .required)
        XCTAssertEqual(request?.attestationPreference, .direct)
        #if !os(visionOS)
        if #available(iOS 18.0, macOS 15.0, *) {
            XCTAssertEqual(request?.excludedCredentials?.map(\.credentialID), [Data("abc".utf8)])
        }
        #endif

        recorder.modal.forEach(dismiss)
        await assertCancelled(register)
    }

    @MainActor
    func testSignInPassesUserVerificationToRequest() async {
        for preference: ASAuthorizationPublicKeyCredentialUserVerificationPreference in [.required, .discouraged] {
            let recorder = RequestRecorder()
            let signIn = startSignIn(recorder.makeManager(), userVerification: preference)
            await waitUntil { !recorder.modal.isEmpty }

            XCTAssertEqual(assertionRequest(in: recorder.modal.first)?.userVerificationPreference, preference)

            recorder.modal.forEach(dismiss)
            await assertCancelled(signIn)
        }
    }

    #if (os(iOS) && !targetEnvironment(macCatalyst)) || os(visionOS)
    @MainActor
    private func startAutoFill(
        _ manager: PasskeyManager,
        userVerification: ASAuthorizationPublicKeyCredentialUserVerificationPreference = .preferred
    ) -> Task<PasskeyAssertionResult, any Error> {
        Task { @MainActor in
            try await manager.beginAutoFillAssistedSignIn(
                relyingPartyIdentifier: "example.com",
                challengeBase64URL: "YQ",
                userVerification: userVerification,
                anchor: ASPresentationAnchor()
            )
        }
    }

    @MainActor
    func testAutoFillPassesUserVerificationToRequest() async {
        let recorder = RequestRecorder()
        let autoFill = startAutoFill(recorder.makeManager(), userVerification: .required)
        await waitUntil { !recorder.autoFill.isEmpty }

        XCTAssertEqual(assertionRequest(in: recorder.autoFill.first)?.userVerificationPreference, .required)

        recorder.autoFill.forEach(dismiss)
        await assertCancelled(autoFill)
    }

    @MainActor
    func testModalRequestCancelsRunningAutoFill() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let autoFill = startAutoFill(manager)
        await waitUntil { !recorder.autoFill.isEmpty }

        let signIn = startSignIn(manager)
        await assertCancelled(autoFill)

        await waitUntil { !recorder.modal.isEmpty }
        recorder.modal.forEach(dismiss)
        await assertCancelled(signIn)
    }

    @MainActor
    func testNewAutoFillCancelsPreviousOne() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let first = startAutoFill(manager)
        await waitUntil { recorder.autoFill.count == 1 }

        let second = startAutoFill(manager)
        await assertCancelled(first)
        await waitUntil { recorder.autoFill.count == 2 }

        // The first request's cleanup must not make the manager forget the second.
        manager.cancelAutoFillAssistedSignIn()
        await assertCancelled(second)
    }

    @MainActor
    func testAutoFillDoesNotStartWhileModalRequestIsPending() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let signIn = startSignIn(manager)
        await waitUntil { !recorder.modal.isEmpty }

        let autoFill = startAutoFill(manager)
        // Give an AutoFill request that did start a chance to be recorded,
        // and end it so a regression fails instead of hanging.
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(recorder.autoFill.isEmpty)
        recorder.autoFill.forEach(dismiss)
        await assertCancelled(autoFill)

        recorder.modal.forEach(dismiss)
        await assertCancelled(signIn)
    }

    @MainActor
    func testAutoFillStaysBlockedUntilEveryModalRequestFinishes() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let first = startSignIn(manager)
        await waitUntil { recorder.modal.count == 1 }
        let second = startSignIn(manager)
        await waitUntil { recorder.modal.count == 2 }

        dismiss(recorder.modal[0])
        await assertCancelled(first)

        let blocked = startAutoFill(manager)
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(recorder.autoFill.isEmpty)
        recorder.autoFill.forEach(dismiss)
        await assertCancelled(blocked)

        dismiss(recorder.modal[1])
        await assertCancelled(second)

        let startedBefore = recorder.autoFill.count
        let allowed = startAutoFill(manager)
        await waitUntil { recorder.autoFill.count > startedBefore }
        recorder.autoFill.forEach(dismiss)
        await assertCancelled(allowed)
    }

    @MainActor
    func testAutoFillStartsAfterModalRequestTaskIsCancelled() async {
        let recorder = RequestRecorder()
        let manager = recorder.makeManager()
        let signIn = startSignIn(manager)
        await waitUntil { !recorder.modal.isEmpty }
        signIn.cancel()
        _ = await signIn.result

        let autoFill = startAutoFill(manager)
        await waitUntil { !recorder.autoFill.isEmpty }
        recorder.autoFill.forEach(dismiss)
        await assertCancelled(autoFill)
    }
    #endif

    // MARK: - Window Anchor Tests

    #if canImport(UIKit)
    private final class StubWindow: UIWindow {
        var stubIsKey = false
        override var isKeyWindow: Bool { stubIsKey }
    }

    @MainActor
    func testSceneAnchorPrefersKeyThenVisibleWindowOfForegroundScene() {
        let hidden = StubWindow(), visible = StubWindow(), key = StubWindow()
        hidden.isHidden = true
        visible.isHidden = false
        key.isHidden = false
        key.stubIsKey = true

        for state in [UIScene.ActivationState.foregroundActive, .foregroundInactive] {
            XCTAssertTrue(PasskeyManager.anchor(among: [hidden, visible, key], sceneState: state) === key)
            XCTAssertTrue(PasskeyManager.anchor(among: [hidden, visible], sceneState: state) === visible)
            XCTAssertNil(PasskeyManager.anchor(among: [hidden], sceneState: state))
        }
        for state in [UIScene.ActivationState.background, .unattached] {
            XCTAssertNil(PasskeyManager.anchor(among: [hidden, visible, key], sceneState: state))
        }
    }
    #endif

    #if os(macOS)
    /// A menu bar icon lives in a visible window that can't become key, like
    /// this borderless one. It must not be mistaken for an app window.
    @MainActor
    func testKeyWindowAnchorSkipsWindowsThatCannotBecomeKey() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 40, height: 30),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }

        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.canBecomeKey)
        XCTAssertNil(PasskeyManager.keyWindowAnchor())
    }

    @MainActor
    func testKeyWindowAnchorFallsBackToVisibleWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: .titled,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }

        XCTAssertTrue(PasskeyManager.keyWindowAnchor() === window)
    }
    #endif

    #endif

    // MARK: - Capability Tests

    func testCapabilityChecks() {
        #if os(iOS) || os(macOS) || os(visionOS)
        XCTAssertTrue(PasskeyCapability.isSupported)
        #else
        XCTAssertFalse(PasskeyCapability.isSupported)
        #endif
        #if (os(iOS) && !targetEnvironment(macCatalyst)) || os(visionOS)
        XCTAssertTrue(PasskeyCapability.isAutoFillSupported)
        #else
        XCTAssertFalse(PasskeyCapability.isAutoFillSupported)
        #endif
    }
}
