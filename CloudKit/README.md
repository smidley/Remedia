# iCloud Sync: the one step at Apple

Remedia's iCloud Sync has two halves.

- **Settings** go through iCloud's key-value store. Nothing is needed at Apple. They sync once iCloud Sync is on for each Apple TV.
- **Sign-ins, the Seerr address and Live TV sources** go into one record in the user's own iCloud, in a container named `iCloud.com.smidley.remedia.sync`. A TestFlight or App Store build saves that record on CloudKit's **Production** side, and Production only takes a kind of record that was put there on purpose. Until that is done, the iCloud Sync row on every Apple TV reads **On, Settings Only** and no sign-in is shared.

This page is that step. It is done once, in a browser, with the Apple Account that owns the developer team. It is not done again for each build, and nothing here touches an Apple TV.

What gets made is in [`schema.ckdb`](schema.ckdb), beside this page: one record type with two fields.

| Name | Type | What it holds |
|---|---|---|
| `Accounts` | the record type | one record for each iCloud user |
| `payload` | Encrypted Bytes | the sign-ins, encrypted by iCloud |
| `version` | Int(64) | the number of the format, 1 today |

The three names are exact, capitals included.

## Steps

### 1. Open the container

1. Go to <https://icloud.developer.apple.com/> and sign in.
2. Choose **CloudKit Database**.
3. In the list at the top of the page, choose `iCloud.com.smidley.remedia.sync`.
4. Set the environment beside it to **Development**.

If that container is not in the list, stop. Nothing below can work without it.

### 2. Make the record type, in Development

5. On the left, under Schema, choose **Record Types**.
6. Click the plus icon at the top of the Record Types panel. Name it `Accounts` and click **Create Record Type**.
7. Click **Add** next to Record Fields. Field name `payload`, type **Encrypted Bytes**.
8. Click **Add** again. Field name `version`, type **Int(64)**.
9. Click **Save Changes**.

### 3. Deploy it to Production

10. On the left, choose **Deploy Schema Changes**.
11. The list of changes should show one new record type, `Accounts`, with `payload` and `version`. Read the three names once more. What is deployed can never be deleted from Production. A wrong name is still easy to fix at this point: go back to Record Types, delete the type and make it again.
12. Click **Deploy**.

By the code, from that moment iCloud Sync carries sign-ins in every build that has the switch, the builds from before this change too (they ask the same container for the same record), on each Apple TV where the switch is on. The steps were done for Remedia's container on 2026-11-21. Whether a build saves the record there is not seen yet.

What that switches on in the builds from before this change: with iCloud Sync on, an Apple TV where nobody is signed in signs in by itself with the sign-in iCloud holds. That happens after **Sign Out, All Devices** on one Apple TV and a new sign-in there: the others, which were signed out with it, come back signed in as that user, and the users and PINs they had saved are not brought back. From the build with this change on, iCloud signs no Apple TV in by itself: an Apple TV that was signed out stays signed out until somebody signs in there. It shows its first screen, or, where it has a Live TV source of its own, Live TV, with the sign-in under Settings. So do this step once each Apple TV has that build, or first switch iCloud Sync off on any Apple TV that still has an older one.

### 4. Check that it took

- In the Console, set the environment to **Production** and open **Record Types**. `Accounts` is there with both fields.
- On an Apple TV with a TestFlight build that has this folder's change (the row can say **On, Settings Only** only from that build on) and a Jellyfin server signed in: Settings, iCloud Sync, switch it on. The row reads **On** and stays so. If it changes to **On, Settings Only**, iCloud would not take the sign-in.
- On a second Apple TV on the same Apple Account that is new to Remedia: the Welcome screen shows an **iCloud** card in front of the Jellyfin card. Select signs in and turns iCloud Sync on there. With nothing in iCloud, that screen shows the Jellyfin card alone.
  - The card is for an Apple TV that is new to Remedia. Once a build with this change has been opened while signed in on an Apple TV, that Apple TV is not offered the card again, also after Remedia is deleted and installed again: a mark in its Keychain outlives the app. An Apple TV that still keeps an older build's sign-in to the same server is not offered it either: that sign-in is in the Keychain too, until it is signed out of. Otherwise whoever holds the remote could delete the app and sign in as its first user with one press, round a profile's PIN.
  - So to see the card on an Apple TV that has an older build signed in, do this there **before this build is first opened on it**: Settings, Jellyfin Server, Sign Out (if it asks, This Device Only). Then delete Remedia. Then install this build. It can be done once: after the sign-in that follows, that Apple TV is marked.
- Send a log (Settings, About, Send Log) and look for one of these lines. A look at iCloud happens when the switch goes on, when the app starts, and when the app comes back to the front.

| Line in the log | What it means |
|---|---|
| `iCloud sign-ins: in step with iCloud` | It worked. The sign-in is in iCloud. |
| `iCloud sign-ins: not in step with iCloud (CKErrorDomain 12 ...)` | iCloud refused the record. Code 12 is what other developers report for a record type that is not in Production. |
| `iCloud sign-ins: iCloud could not be reached (...)` | No answer from iCloud, as with no network. Nothing was refused. |
| `iCloud sign-ins: this Apple TV was changed to match iCloud` | That look signed this Apple TV out, took the Seerr address, or took or removed a Live TV source, because another Apple TV had changed it. |
| `iCloud sign-in to offer: found` | The Welcome screen of an Apple TV with no sign-in found one in iCloud. `none, ...` says why it found none: `none, Remedia was signed in on this Apple TV before` is an Apple TV that is marked, `none, this Apple TV still keeps a sign-in to its server` one that an older build left signed in, and `none, it was signed out of on this Apple TV` one that was signed out of under an older build, with Remedia not deleted since. `none, iCloud Sync is on here, ...` is an Apple TV where the switch is on, which was therefore signed in before. |
| `iCloud sign-ins: iCloud holds a Jellyfin sign-in, which no look takes by itself` | iCloud Sync is on, and iCloud holds a sign-in this Apple TV does not have: nobody is signed in here, or it is signed in to another server. iCloud's sign-in is left where it is. Written once for each start and each change of that sign-in. |
| `Sign-in from iCloud refused: jellyfin` | Written beside the line above, by the same look. The server was asked nothing: the sign-in was left in iCloud. |
| `iCloud sign-in to offer: this Apple TV is marked as one Remedia was signed in on` | Written once, the first time a build with this change runs signed in on that Apple TV. From then on it is offered no card. |
| `iCloud sign-in to offer: this Apple TV could not be marked as one Remedia was signed in on` | The Keychain would not keep the mark. Until it does, that Apple TV still counts as new to Remedia. |

The row reading **Sign in to iCloud on this device** is something else: the Apple TV has no iCloud account that apps may use (tvOS Settings, Users and Accounts).

## The same from Terminal, with the file

Steps 5 to 9 can be one command that reads `schema.ckdb`, so no name is typed by hand. It needs a management token, which lets a tool change the schema of every container the team has. Take it off the Mac when done.

Save a token. Apple's tool opens CloudKit Console to make one (it is under the Settings of your account there, and is shown only once) and asks for it to be pasted:

```bash
xcrun cktool save-token --type management
```

Check the file against the container and put it into Development. The team id is the project's own, read from the project file:

```bash
TEAM_ID=$(grep -m1 -o 'DEVELOPMENT_TEAM = [A-Z0-9]*' Remedia.xcodeproj/project.pbxproj | cut -d' ' -f3)
xcrun cktool import-schema --team-id "$TEAM_ID" --container-id iCloud.com.smidley.remedia.sync --environment development --validate --file CloudKit/schema.ckdb
```

Then do steps 10 to 12 in the Console. Apple's tool cannot deploy to Production.

To see what Production has afterwards:

```bash
TEAM_ID=$(grep -m1 -o 'DEVELOPMENT_TEAM = [A-Z0-9]*' Remedia.xcodeproj/project.pbxproj | cut -d' ' -f3)
xcrun cktool export-schema --team-id "$TEAM_ID" --container-id iCloud.com.smidley.remedia.sync --environment production
```

Take the token off the Mac:

```bash
xcrun cktool remove-token --type management
```

## If the record ever changes

The app writes the record in `RemediaCore/Sync/AccountVault.swift`. A build that writes a field Production does not have is refused the same way as today, with nothing lost and nothing synced. So a new field goes into `schema.ckdb` first, then through the steps above, and only then into a TestFlight build. Fields can be added later. A deployed field can never be removed or changed to another type, and an encrypted field has to be made as encrypted from the start.

A new thing for iCloud to carry is not a new field. Every sign-in, every Live TV source and the Seerr address are entries inside `payload`, so adding a kind of entry changes nothing at Apple.

The unit test `test_aRecordShapedAsTheSchemaFileSays_isOneTheVaultReads` fails when the file and the reading side of the vault no longer agree. It does not see what the vault writes: after a merge that touches `AccountVault.swift`, read its `save` against the file.

## Where this comes from

- The format of `schema.ckdb` and the type names `ENCRYPTED BYTES` and `INT64`: Apple's "Integrating a Text-Based Schema into Your Workflow".
- Steps 5 to 9 and 10 to 12, with the button names: Apple's "Inspecting and Editing an iCloud Container's Schema" and "Deploying an iCloud Container's Schema".
- That an encrypted field must exist in the schema as an encrypted type before a build that relies on it ships: Apple's "Encrypting User Data".
- That a store-signed build uses Production: `xcodebuild -help`, under `iCloudContainerEnvironment` ("defaults to Development when development signing or Production when distribution signing"). `Scripts/testflight.sh` does not set it.
- The `cktool` commands: its own help (`xcrun cktool help import-schema`) and Apple's "Using cktool" page.

Not checked, because it needs an Apple login: the schema file was not run through `cktool validate-schema`, the names **Encrypted Bytes** and **Int(64)** in the Console's type menu are as remembered and may read a little differently, and nobody has seen CloudKit answer a Remedia build. Code 12 for a missing record type comes from other developers' reports, not from Apple's documentation.
