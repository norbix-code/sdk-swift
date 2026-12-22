# HUB · Files

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `disableFiles` | `PUT` | `/{version}/files/disable` | `project` |
| `enableFiles` | `PUT` | `/{version}/files/enable` | `project` |
| `deleteFilesTrigger` | `DELETE` | `/{version}/files/triggers/{triggerId}` | `project` |
| `disableFilesTrigger` | `PATCH` | `/{version}/files/triggers/{triggerId}/disable` | `project` |
| `enableFilesTrigger` | `PATCH` | `/{version}/files/triggers/{triggerId}/enable` | `project` |
| `getFilesTrigger` | `GET` | `/{version}/files/triggers/{id}` | `project` |
| `getFilesTriggers` | `GET` | `/{version}/files/triggers` | `project` |
| `saveFilesTrigger` | `POST` | `/{version}/files/triggers` | `project` |
| `deleteFilesIntegration` | `DELETE` | `/{version}/files/integrations/{Id}` | `project` |
| `disableFilesIntegration` | `PUT` | `/{version}/files/integrations/{Id}/disable` | `project` |
| `enableFilesIntegration` | `PUT` | `/{version}/files/integrations/{Id}/enable` | `project` |
| `getFilesIntegration` | `GET` | `/{version}/files/integrations/{id}` | `project` |
| `getFilesIntegrations` | `GET` | `/{version}/files/integrations` | `project` |
| `saveFilesIntegration` | `POST` | `/{version}/files/integrations` | `project` |
| `setFilesIntegrationAsDefault` | `PUT` | `/{version}/files/integrations/{Id}/default` | `project` |
| `testFilesIntegration` | `POST` | `/{version}/files/integrations/test` | `project` |
| `getFolderFiles` | `GET` | `/{version}/files/folder` | `project` |
| `getFile` | `GET` | `/{version}/files/item` | `project` |
| `makeFilePublic` | `POST` | `/{version}/files/item/public` | `project` |
| `makeFilePrivate` | `POST` | `/{version}/files/item/private` | `project` |
| `makeFolderPublic` | `POST` | `/{version}/files/folder/public` | `project` |
| `makeFolderPrivate` | `POST` | `/{version}/files/folder/private` | `project` |
| `getFileById` | `GET` | `/{version}/files/item/by-id` | `project` |
| `getFileCopies` | `GET` | `/{version}/files/item/by-id/copies` | `project` |
| `updateFilesMaxUploadSize` | `PATCH` | `/{version}/files/settings/max-upload-size` | `project` |

## The biggest file

`updateFilesMaxUploadSize` sets the biggest file the project accepts, for every
environment: `maxUploadSizeMb`, 1 to 5120. A bigger upload is refused when it is
committed, and an import from a link stops at the limit. The current value is
`maxUploadSizeMb` on the project; none means 500.

## Public links

Four calls turn the public link on and off. They are dashboard actions, so
they need the caller's token — only *reading* the resulting link does not
(`NorbixApi`'s `files.getPublicFile`).

| Call | What it does |
| --- | --- |
| `makeFilePublic` | Publishes one file. Answers with the `nbpf_…` public id. |
| `makeFilePrivate` | Takes that file's link away. Refused while a folder above it is public — switch the folder off instead. |
| `makeFolderPublic` | Publishes a whole folder prefix: one record, however many files sit under it, at any depth. The root cannot be published. |
| `makeFolderPrivate` | Takes back every link inside the folder, including per-file ones. |

```swift
_ = try await client.files.makeFolderPublic([
    "filesIntegrationId": "nbin_1",
    "path": "docs"
])
```

`getFolderFiles` then reports the published prefixes under `publicFolders`,
and `getFile` reports `isPublic` / `publicUrl` for a single file.

## Files by id

`getFileById` reads one file by its stable `nbfl_…` id (derived from the
file's path, so the same on every listing and in a record's file field; a
moved file has a new id). Both ids go in the query string; the answer is the
`getFile` shape (`file`, `isPublic`, `publicUrl`); an unknown id is a `404`.

```swift
let info = try await client.files.getFileById([
    "filesIntegrationId": "nbin_1",
    "id": "nbfl_7f3…"
])
```

`getFileCopies` lists the copies Norbix made of a picture (the resized
pictures of `images.resize`), with the same two query parameters. The answer
has `copies`: one item per copy with `file` (its own id, path and size) and
`variant` (e.g. `medium`). Read-only: deleting the file deletes its copies.

```swift
let copies = try await client.files.getFileCopies([
    "filesIntegrationId": "nbin_1",
    "id": "nbfl_7f3…"
])
```

## Testing an integration before you save it

`testFilesIntegration` tries the credentials against the storage provider and
answers whether they work. Nothing is saved — use it before
`saveFilesIntegration` to tell a bad key from a bad bucket.
