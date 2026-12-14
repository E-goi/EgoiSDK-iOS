# Security

What the SDK stores and sends, and why it uses a push-scoped key.

## Use the push SDK key, never the account API key

Anything inside an app can be extracted by someone with the app and a few free tools. An account API key there would give that person full access to your E-goi account.

That's why the SDK takes a **push SDK key**. It is tied to one push app and can only:

- register a device token;
- report notification events.

You can rotate it in the push app settings at any time. The previous SDK (EgoiPushLibrary 2.x) used the account API key: if you shipped an app with it, rotate that key.

## What is stored on the device

| Data | Where |
|---|---|
| App ID and SDK key | Keychain, shared with the extension through the App Group, readable after first unlock, never synced to other devices |
| Token, contact identity, pending geopushes, badge count | App Group `UserDefaults` |
| Events not sent yet | Files in the App Group container, deleted once sent or after 7 days |

## What is sent

Only to the configured E-goi server, over https:

- the Firebase token and, if you call ``EgoiPush/identify(field:value:)``, the field and value you pass;
- events with the contact ID, message hash and mailing ID from the push;
- a User-Agent with the SDK version, iOS version and device model.

Campaign images are downloaded over https only, up to 10 MB.
