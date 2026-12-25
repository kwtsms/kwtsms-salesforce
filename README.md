<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/readme-header-dark.png">
  <img alt="kwtSMS for Salesforce" src=".github/assets/readme-header-light.png">
</picture>

# kwtSMS SMS Gateway for Salesforce

[![Salesforce](https://img.shields.io/badge/Salesforce-00A1E0?style=flat&logo=salesforce&logoColor=white)](https://appexchange.salesforce.com)
[![Version](https://img.shields.io/badge/version-0.6.0-blue)](https://github.com/kwtsms/kwtsms-salesforce/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Apex](https://img.shields.io/badge/Apex-API%2060.0-blueviolet)](https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/)
[![LWC](https://img.shields.io/badge/LWC-Lightning%20Web%20Components-orange)](https://developer.salesforce.com/docs/platform/lwc/guide/)
[![kwtSMS](https://img.shields.io/badge/kwtSMS-SMS%20Gateway-FFA200)](https://kwtsms.com)
[![Arabic Support](https://img.shields.io/badge/SMS-English%20%7C%20Arabic-success)](https://kwtsms.com)

A free Salesforce app that integrates the kwtSMS SMS gateway into your Salesforce org, enabling automated SMS notifications for orders, cases, and custom flows.

All kwtSMS integrations: [kwtsms.com/integrations](https://www.kwtsms.com/integrations/)

## Features

- **5-tab admin UI**: Dashboard, Settings, Gateway, Logs, Help, all inside a single Lightning App
- **Order and Case notifications**: Send SMS automatically when orders or cases are created or updated
- **Flow Builder integration**: Drag-and-drop "Send SMS via kwtSMS" invocable action usable in any Salesforce Flow
- **English and Arabic messages**: ready templates in both languages
- **Bulk SMS**: Queue-based bulk sending with Queueable overflow handling for large recipient lists
- **SMS template management**: Reusable templates with placeholder variables
- **Full SMS logging**: Searchable activity log with status filtering
- **Daily sync job**: Automatic balance, sender ID, and coverage refresh via scheduled Apex

## Prerequisites

- A Salesforce org running Sales Cloud or Service Cloud (Enterprise Edition or higher recommended)
- An active kwtSMS account. Sign up at [kwtsms.com](https://kwtsms.com)
- Salesforce CLI (`sf`)

## Installation

The app is not on AppExchange yet. Install it from this repository with the Salesforce CLI:

```bash
git clone https://github.com/kwtsms/kwtsms-salesforce.git
cd kwtsms-salesforce
sf org login web --alias my-org
sf project deploy start --target-org my-org
sf org assign permset --name KwtSMS_Admin --target-org my-org
```

First installation only: create the default settings, message templates and the daily sync job.

```bash
echo "new KwtSMSPostInstall().onInstall(null);" > setup.apex
sf apex run --file setup.apex --target-org my-org
```

## Configuration

1. After installation, open the **kwtSMS** Lightning App from the App Launcher.
2. Go to the **Settings** tab and enter your kwtSMS API credentials.
3. Click **Login** on the **Gateway** tab to validate the connection.
4. On the **Settings** tab, switch on **Gateway Enabled** and the events you want, edit the templates, then save. A new installation has the gateway switched off, and nothing is sent until you switch it on.
5. Assign permission sets:
   - `kwtSMS Admin` to the users who manage the app, its settings and logs.
   - `kwtSMS User` to every other user who sends SMS, including users whose record changes start the order and case flows.

   Give both permission sets to trusted users only. Besides flows, they allow calling the **Send SMS via kwtSMS** action (`KwtSMSSendAction`) through the Salesforce REST API with any number and any text, on your kwtSMS balance.

   Users with `kwtSMS User` see their own SMS log records (and, through the role hierarchy, those of their reports). `kwtSMS Admin` sees all of them.

### Upgrading an org that already has kwtSMS

Before you upgrade, open **Setup > Sharing Settings** and set the default internal and external access of **SMS Log** to **Private**. A package upgrade does not change this setting, and while it is still public one of the included Apex tests fails, which stops a deployment that runs tests.

A deployment with the CLI also needs the daily sync job stopped first, because Salesforce does not replace a class that has a scheduled job:

```bash
echo "for (CronTrigger t : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = 'kwtSMS Daily Sync']) System.abortJob(t.Id);" > stop.apex
sf apex run --file stop.apex --target-org my-org
sf project deploy start --target-org my-org
echo "KwtSMSSyncJob.schedule();" > start.apex
sf apex run --file start.apex --target-org my-org
```

A log record with status **Unconfirmed** means kwtSMS did not answer: check the number before sending again.

## Local Development

```bash
# Clone the repository
git clone https://github.com/kwtsms/kwtsms-salesforce.git
cd kwtsms-salesforce

# Run the setup script
bash scripts/setup.sh
```

See `scripts/setup.sh` for the full step-by-step dev environment setup.

## Links

- Website: [kwtsms.com](https://kwtsms.com)
- Support: support@kwtsms.com

## License

MIT License. See LICENSE for details.
