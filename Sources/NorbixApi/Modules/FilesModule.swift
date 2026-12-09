import Foundation
import NorbixCore

// MARK: - Models

/// Where a stored file physically lives.
///
/// The gateway may send the provider as a name (`"AwsS3"`) or as its numeric
/// ordinal. Both are decoded; anything unrecognised becomes `.unknown` so a
/// new provider added on the server never breaks decoding.
public enum FileStorageProvider: String, Codable, Sendable, Equatable, CaseIterable {
    case local = "Local"
    case awsS3 = "AwsS3"
    case azureBlobStorage = "AzureBlobStorage"
    case googleCloudStorage = "GoogleCloudStorage"
    case ftp = "Ftp"
    case appleICloud = "AppleICloud"
    case dropBox = "DropBox"
    case googleDrive = "GoogleDrive"
    case unknown = "Unknown"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let name = try? container.decode(String.self) {
            self = FileStorageProvider.allCases.first {
                $0.rawValue.caseInsensitiveCompare(name) == .orderedSame
            } ?? .unknown
        } else if let ordinal = try? container.decode(Int.self) {
            // Ordinals must match the gateway `FileProvider` enum order.
            let byOrdinal: [FileStorageProvider] = [
                .local, .awsS3, .azureBlobStorage, .googleCloudStorage,
                .ftp, .appleICloud, .dropBox, .googleDrive
            ]
            self = (ordinal >= 0 && ordinal < byOrdinal.count) ? byOrdinal[ordinal] : .unknown
        } else {
            self = .unknown
        }
    }
}

/// Metadata of a single stored file.
public struct FileResource: Codable, Sendable, Equatable {
    /// File view-id, e.g. `nbfl_xxx`.
    public let id: String
    /// Original filename supplied at upload time, e.g. `invoice.pdf`.
    public let originalFileName: String?
    /// File extension without the dot, e.g. `pdf`. Maps to the wire field
    /// `extension` (renamed here because `extension` is a Swift keyword).
    public let fileExtension: String?
    /// Name the file is stored under inside the provider.
    public let storedFileName: String?
    /// File size in bytes, when the provider reports it.
    public let sizeBytes: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case originalFileName
        case fileExtension = "extension"
        case storedFileName
        case sizeBytes
    }

    public init(
        id: String,
        originalFileName: String? = nil,
        fileExtension: String? = nil,
        storedFileName: String? = nil,
        sizeBytes: Int? = nil
    ) {
        self.id = id
        self.originalFileName = originalFileName
        self.fileExtension = fileExtension
        self.storedFileName = storedFileName
        self.sizeBytes = sizeBytes
    }
}

/// A file together with where it lives — the files integration, the storage
/// provider, and the path/prefix inside that provider.
public struct FileRef: Codable, Sendable, Equatable {
    /// Metadata of the file itself.
    public let resource: FileResource
    /// Files integration the file belongs to, e.g. `nbin_xxx`.
    public let integrationId: String
    /// Storage provider that physically holds the file.
    public let provider: FileStorageProvider
    /// Provider path / prefix the file sits under.
    public let path: String
    /// The address anyone can open without signing in. `nil` unless the file
    /// really is public.
    public let publicUrl: String?
    /// `true` when anyone holding `publicUrl` can read this file without
    /// signing in — because the file was made public, or because a folder
    /// above it was. `nil` when the gateway did not say.
    public let isPublic: Bool?

    public init(
        resource: FileResource,
        integrationId: String,
        provider: FileStorageProvider,
        path: String,
        publicUrl: String? = nil,
        isPublic: Bool? = nil
    ) {
        self.resource = resource
        self.integrationId = integrationId
        self.provider = provider
        self.path = path
        self.publicUrl = publicUrl
        self.isPublic = isPublic
    }
}

/// One folder in a listing that anyone can read from without signing in.
///
/// Sent alongside the plain `folders` prefix list, so a client that does not
/// know about public folders keeps working.
public struct PublicFolder: Codable, Sendable, Equatable {
    /// The folder prefix, exactly as it appears in `folders`.
    public let path: String
    /// The record that makes it public — its own, or a folder above it.
    public let publicId: String
    /// The base a file inside this folder is served from. Ends with a slash.
    public let publicUrl: String?
    /// `true` when a folder ABOVE this one is what makes it public.
    public let inherited: Bool?

    public init(
        path: String,
        publicId: String,
        publicUrl: String? = nil,
        inherited: Bool? = nil
    ) {
        self.path = path
        self.publicId = publicId
        self.publicUrl = publicUrl
        self.inherited = inherited
    }
}

/// One page of a path listing.
///
/// Norbix does not model folders as entities — object storage only has shared
/// key prefixes. A listing therefore returns the files directly under the
/// requested path plus the immediate sub-folder names (plain strings).
public struct FileListPage: Sendable {
    /// Files directly under the requested path (not recursive).
    public let files: [FileRef]
    /// Immediate sub-folder names one level down.
    public let folders: [String]
    /// The subset of `folders` anyone can read from without signing in.
    /// Empty when nothing under this path is public.
    public let publicFolders: [PublicFolder]
    /// `true` when more files can be fetched with `nextCursor`.
    public let hasMore: Bool
    /// Cursor to pass back as `startingAfter` to fetch the next page.
    public let nextCursor: String?

    public init(
        files: [FileRef] = [],
        folders: [String] = [],
        publicFolders: [PublicFolder] = [],
        hasMore: Bool = false,
        nextCursor: String? = nil
    ) {
        self.files = files
        self.folders = folders
        self.publicFolders = publicFolders
        self.hasMore = hasMore
        self.nextCursor = nextCursor
    }
}

extension FileListPage: Decodable {
    private enum CodingKeys: String, CodingKey {
        case list
        case folders
        case publicFolders
    }

    /// Mirrors the gateway `PaginatedResponse<FileResourceRefDto>` block.
    private struct ListBlock: Decodable {
        let items: [FileRef]?
        let hasMore: Bool?
        let startingAfter: String?
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let block = try container.decodeIfPresent(ListBlock.self, forKey: .list)
        self.files = block?.items ?? []
        self.hasMore = block?.hasMore ?? false
        self.nextCursor = block?.startingAfter
        self.folders = try container.decodeIfPresent([String].self, forKey: .folders) ?? []
        self.publicFolders = try container.decodeIfPresent(
            [PublicFolder].self, forKey: .publicFolders
        ) ?? []
    }
}

/// Metadata for a single file plus its public-access info.
public struct FileDetails: Decodable, Sendable {
    /// The file, or `nil` when the gateway reported an error.
    public let file: FileRef?
    /// Read-only public-access flag from the provider ACL. `nil` means
    /// "unknown" — Norbix only reports public access, it does not manage it.
    public let isPublic: Bool?
    /// Public URL of the file, when known.
    public let publicUrl: String?

    public init(file: FileRef?, isPublic: Bool? = nil, publicUrl: String? = nil) {
        self.file = file
        self.isPublic = isPublic
        self.publicUrl = publicUrl
    }
}

/// A copy Norbix made of a file — a resized picture `images.resize` made —
/// and which copy it is. Mirrors the gateway `FileCopyDto`.
public struct FileCopy: Codable, Sendable, Equatable {
    /// The copy itself: its own file id, path and size.
    public let file: FileRef
    /// Which copy it is, for example `"medium"` or `"300x150"`.
    public let variant: String

    public init(file: FileRef, variant: String) {
        self.file = file
        self.variant = variant
    }

    private enum CodingKeys: String, CodingKey { case file, variant }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.file = try c.decode(FileRef.self, forKey: .file)
        self.variant = try c.decodeIfPresent(String.self, forKey: .variant) ?? ""
    }
}

/// The copies Norbix made of one file (`getFileCopies`).
public struct FileCopies: Decodable, Sendable {
    /// Every copy of the file; empty when it has none.
    public let copies: [FileCopy]

    public init(copies: [FileCopy]) {
        self.copies = copies
    }

    private enum CodingKeys: String, CodingKey { case copies }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.copies = try c.decodeIfPresent([FileCopy].self, forKey: .copies) ?? []
    }
}

/// One step of a files-integration test — for example the upload, the read,
/// the listing or the delete. Mirrors the gateway `IntegrationTestResultItemDto`.
public struct IntegrationTestResultItem: Codable, Sendable, Equatable {
    /// What was tried: `"UploadFile"`, `"GetFile"`, `"GetAllFiles"` or `"DeleteFile"`.
    public let operation: String
    /// How it went: `"OK"`, `"FAILED"`, or `"NOT_TESTED"` once an earlier step failed.
    public let result: String
    /// Why the step failed. `nil` or empty when it passed.
    public let errors: [String]?

    public init(operation: String, result: String, errors: [String]? = nil) {
        self.operation = operation
        self.result = result
        self.errors = errors
    }
}

/// Answer of `testFilesIntegration(...)`: one entry per step of the live
/// probe. Mirrors the gateway `TestFilesIntegrationResponse`.
public struct TestFilesIntegrationResponse: Decodable, Sendable, Equatable {
    /// The steps in the order the gateway ran them. Empty when the gateway
    /// sent none.
    public let items: [IntegrationTestResultItem]

    public init(items: [IntegrationTestResultItem] = []) {
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try container.decodeIfPresent(
            [IntegrationTestResultItem].self, forKey: .items
        ) ?? []
    }
}

/// Decodes the `{ "url": ... }` envelope shared by the upload-url and
/// signed-url endpoints. The sibling `responseStatus` field is ignored.
private struct FileUrlEnvelope: Decodable {
    let url: String?
}

// MARK: - Module

/// File operations on the API plane.
///
/// Every file lives inside a **files integration** (`integrationId`, e.g.
/// `nbin_xxx`) and is addressed by a **path** inside that integration's
/// storage. There is no global file id — `integrationId` + `path` identify
/// a file.
///
/// **Uploading** is a two-step, direct-to-provider flow so the bytes never
/// pass through Norbix:
///
/// 1. `requestUploadUrl(...)` — get a pre-signed `PUT` URL.
/// 2. PUT the file bytes to that URL yourself (e.g. with `URLSession`).
/// 3. `commitUpload(...)` — tell Norbix the upload finished.
///
/// **Downloading**: `getSignedUrl(...)` returns a URL the client downloads
/// straight from the provider, or `download(...)` streams the bytes through
/// the API.
public final class FilesModule: Sendable {
    let transport: Transport

    init(transport: Transport) {
        self.transport = transport
    }

    // MARK: - Upload

    /// Step 1 of an upload: ask the gateway for a pre-signed `PUT` URL the
    /// client uploads the file bytes to directly.
    ///
    /// ```swift
    /// let url = try await client.files.requestUploadUrl(
    ///     integrationId: "nbin_123",
    ///     path: "docs/invoice.pdf",
    ///     contentType: "application/pdf"
    /// )
    /// var req = URLRequest(url: URL(string: url)!)
    /// req.httpMethod = "PUT"
    /// _ = try await URLSession.shared.upload(for: req, from: fileData)
    /// ```
    ///
    /// - Returns: the pre-signed `PUT` URL.
    @discardableResult
    public func requestUploadUrl(
        integrationId: String,
        path: String,
        contentType: String,
        expirationSeconds: Int? = nil,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> String {
        var body: [String: Any] = [
            "filesIntegrationId": integrationId,
            "path": path,
            "contentType": contentType
        ]
        if let expirationSeconds { body["expirationSeconds"] = expirationSeconds }

        let envelope = try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/upload-url",
            method: "POST",
            request: body,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileUrlEnvelope.self
        )
        return try Self.requireUrl(envelope.url)
    }

    /// Step 3 of an upload: confirm the bytes were uploaded so the gateway
    /// records the file. Call this after the `PUT` to `requestUploadUrl`'s
    /// URL succeeds.
    public func commitUpload(
        integrationId: String,
        path: String,
        contentType: String? = nil,
        sizeBytes: Int? = nil,
        fileName: String? = nil,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws {
        var body: [String: Any] = [
            "filesIntegrationId": integrationId,
            "path": path
        ]
        if let contentType { body["contentType"] = contentType }
        if let sizeBytes { body["sizeBytes"] = sizeBytes }
        if let fileName { body["fileName"] = fileName }

        _ = try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/commit",
            method: "POST",
            request: body,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    // MARK: - Browse

    /// List the files and sub-folders directly under a path.
    ///
    /// ```swift
    /// let page = try await client.files.list(integrationId: "nbin_123", path: "docs")
    /// for file in page.files { print(file.resource.originalFileName ?? file.resource.id) }
    /// if page.hasMore {
    ///     let next = try await client.files.list(
    ///         integrationId: "nbin_123", path: "docs", startingAfter: page.nextCursor
    ///     )
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - path: Path prefix to list. `nil` or empty lists the root.
    ///   - pageSize: Number of files per page. Server default is 50.
    ///   - startingAfter: Cursor from a previous page's `nextCursor`.
    ///   - query: Extra raw query parameters for advanced callers.
    public func list(
        integrationId: String,
        path: String? = nil,
        pageSize: Int? = nil,
        startingAfter: String? = nil,
        query: [String: Any] = [:],
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> FileListPage {
        var req = query
        req["filesIntegrationId"] = integrationId
        if let path { req["path"] = path }
        if let paging = Self.pagingJsv(pageSize: pageSize, startingAfter: startingAfter) {
            req["paging"] = paging
        }
        return try await transport.send(
            path: "/{version}/files/{filesIntegrationId}",
            method: "GET",
            request: req,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileListPage.self
        )
    }

    /// Get metadata for a single file, including public-access info.
    ///
    /// ```swift
    /// let details = try await client.files.getInfo(
    ///     integrationId: "nbin_123", path: "docs/invoice.pdf"
    /// )
    /// print(details.file?.resource.sizeBytes ?? 0)
    /// ```
    public func getInfo(
        integrationId: String,
        path: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> FileDetails {
        try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/info",
            method: "GET",
            request: ["filesIntegrationId": integrationId, "path": path],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileDetails.self
        )
    }

    /// Get metadata for a single file by its **stable id** — the `nbfl_…` id
    /// every Files call returns (or its bare UUID).
    ///
    /// A file's id is derived from its path inside the integration, so the
    /// same file has the same id on every listing, in `getInfo`, here, and in
    /// a record's file field; a moved file has a new id. Use it to show a name
    /// for a file id stored in a record. Answers the `getInfo` shape; an id no
    /// file of the integration has is a `404` (file not found).
    ///
    /// ```swift
    /// let details = try await client.files.getFileById(
    ///     integrationId: "nbin_123", id: "nbfl_7f3…"
    /// )
    /// print(details.file?.resource.originalFileName ?? "?")
    /// ```
    public func getFileById(
        integrationId: String,
        id: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> FileDetails {
        try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/by-id/{id}",
            method: "GET",
            request: ["filesIntegrationId": integrationId, "id": id],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileDetails.self
        )
    }

    /// List the copies Norbix made of a file — the resized pictures
    /// `images.resize` made of it — each with its own file id, path and size
    /// and its `variant` (which copy it is, e.g. `"medium"`). Read-only:
    /// deleting the file deletes its copies. `id` is the original's
    /// `nbfl_…` id or its bare UUID.
    ///
    /// ```swift
    /// let copies = try await client.files.getFileCopies(
    ///     integrationId: "nbin_123", id: "nbfl_7f3…"
    /// )
    /// for copy in copies.copies { print(copy.variant, copy.file.resource.id) }
    /// ```
    public func getFileCopies(
        integrationId: String,
        id: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> FileCopies {
        try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/by-id/{id}/copies",
            method: "GET",
            request: ["filesIntegrationId": integrationId, "id": id],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileCopies.self
        )
    }

    // MARK: - Download

    /// Get a pre-signed `GET` URL the client downloads straight from the
    /// storage provider. Prefer this over `download(...)` in UI code — the
    /// bytes do not pass through Norbix.
    ///
    /// - Returns: the pre-signed `GET` URL.
    @discardableResult
    public func getSignedUrl(
        integrationId: String,
        path: String,
        expirationSeconds: Int? = nil,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> String {
        var req: [String: Any] = ["filesIntegrationId": integrationId, "path": path]
        if let expirationSeconds { req["expirationSeconds"] = expirationSeconds }

        let envelope = try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/sign",
            method: "GET",
            request: req,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: FileUrlEnvelope.self
        )
        return try Self.requireUrl(envelope.url)
    }

    /// Download the file body as raw `Data` (streamed through the API).
    public func download(
        integrationId: String,
        path: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> Data {
        try await transport.downloadData(
            path: "/{version}/files/{filesIntegrationId}/download",
            method: "GET",
            request: ["filesIntegrationId": integrationId, "path": path],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Download the file straight to a local file URL.
    ///
    /// ```swift
    /// let dest = URL.temporaryDirectory.appending(path: "invoice.pdf")
    /// try await client.files.download(
    ///     integrationId: "nbin_123", path: "docs/invoice.pdf", to: dest
    /// )
    /// ```
    public func download(
        integrationId: String,
        path: String,
        to destination: URL,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws {
        let data = try await download(
            integrationId: integrationId,
            path: path,
            timeout: timeout,
            bearerToken: bearerToken
        )
        try data.write(to: destination, options: .atomic)
    }

    // MARK: - Delete

    /// Delete a single file from the storage provider.
    public func delete(
        integrationId: String,
        path: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws {
        _ = try await transport.send(
            path: "/{version}/files/{filesIntegrationId}",
            method: "DELETE",
            request: ["filesIntegrationId": integrationId, "path": path],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Bulk-delete files from the storage provider (max 100 per call).
    public func deleteMany(
        integrationId: String,
        paths: [String],
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws {
        _ = try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/bulk",
            method: "DELETE",
            request: ["filesIntegrationId": integrationId, "paths[]": paths],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    // MARK: - Integration

    /// Run a live probe against a files integration: the gateway uploads a
    /// small file, reads it, lists the folder and deletes the file again, and
    /// answers one result per step.
    ///
    /// Gateway route: `POST /{version}/files/{filesIntegrationId}/test`
    ///
    /// The probe writes to the storage, so the caller needs the
    /// `files:create` permission. This is the API-plane twin of the Hub's
    /// `testFilesIntegration` (`POST /{version}/files/integrations/test`),
    /// which is meant for the dashboard.
    ///
    /// ```swift
    /// let result = try await client.files.testFilesIntegration(integrationId: "nbin_123")
    /// for step in result.items where step.result != "OK" {
    ///     print(step.operation, step.errors ?? [])
    /// }
    /// ```
    ///
    /// - Parameter integrationId: the files integration to probe, e.g. `nbin_xxx`.
    /// - Returns: one `IntegrationTestResultItem` per step.
    /// - Throws: `NorbixError` when the gateway answers with an error status
    ///   (for example an unknown integration or a missing permission).
    public func testFilesIntegration(
        integrationId: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> TestFilesIntegrationResponse {
        try await transport.send(
            path: "/{version}/files/{filesIntegrationId}/test",
            method: "POST",
            request: ["filesIntegrationId": integrationId],
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken,
            as: TestFilesIntegrationResponse.self
        )
    }

    // MARK: - Public links

    /// Read a file somebody made public.
    ///
    /// Gateway route: `GET /{version}/files/public/{PublicId}/{Name*}`
    ///
    /// **No sign-in.** The call deliberately goes out with no `Authorization`
    /// header (`scope: .unauthenticated`), because the link has to work in an
    /// e-mail, in an `<img src>`, or in a browser on a stranger's phone. The
    /// unguessable `nbpf_…` id is the whole credential.
    ///
    /// Answers with the file's raw bytes. When the storage provider can sign
    /// its own links (Amazon S3, Azure Blob, Google Cloud Storage) the gateway
    /// replies `302` and `URLSession` follows it, so the bytes come straight
    /// from the provider and never pass through Norbix.
    ///
    /// Every miss — unknown id, wrong name, made private again, file gone — is
    /// the same plain `404`. That is deliberate: a more precise answer would
    /// tell a stranger that the file exists.
    ///
    /// - Parameters:
    ///   - publicId: the `nbpf_…` id from the link.
    ///   - name: what follows the id — the file's name for a file link, or the
    ///     path inside the folder for a folder link (`2026/q1/report.pdf`).
    ///     Its slashes stay slashes.
    public func getPublicFile(
        publicId: String,
        name: String,
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        try await transport.downloadData(
            path: "/{version}/files/public/{publicId}/{name}",
            method: "GET",
            request: ["publicId": publicId, "name": name],
            scope: .unauthenticated,
            timeout: timeout
        )
    }

    // MARK: - Helpers

    private static func requireUrl(_ url: String?) throws -> String {
        guard let url, !url.isEmpty else {
            throw NorbixError(
                message: "The gateway response did not contain a URL.",
                code: "NORBIX_EMPTY_RESPONSE"
            )
        }
        return url
    }

    /// Builds the JSV value the gateway expects for the `paging` query
    /// parameter, e.g. `{pageSize:50,startingAfter:"cursor"}`.
    private static func pagingJsv(pageSize: Int?, startingAfter: String?) -> String? {
        var parts: [String] = []
        if let pageSize { parts.append("pageSize:\(pageSize)") }
        if let startingAfter {
            let escaped = startingAfter.replacingOccurrences(of: "\"", with: "\"\"")
            parts.append("startingAfter:\"\(escaped)\"")
        }
        guard !parts.isEmpty else { return nil }
        return "{\(parts.joined(separator: ","))}"
    }
}
