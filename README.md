# Partner Payment System · MBR2 — install package

What is in this folder

| File | What it is |
|---|---|
| `index.html` | The whole app (one page). |
| `manifest.webmanifest`, `sw.js`, `icon-192.png`, `icon-512.png` | Make the app installable on phones and computers. Keep them in the same folder as `index.html`. |
| `schema_full.sql` | Database for a **brand-new** system (base tables + roles + change log). |
| `schema_upgrade_only.sql` | Everything added after the original schema (roles, change log, email login). Use it if your live system runs only the original schema. |
| `schema_update3_login.sql` | **Only the email-login part.** Use it if you already ran the earlier upgrade (roles and change log). Nothing to edit. |
| `README_KM.md` | Short daily-use guide in Khmer. |

---

## A. Upgrade your live system (you already have the app running)

**Which SQL file?**
- You already have roles and the change log (the header shows Admin/Officer): run **`schema_update3_login.sql`** only. Nothing to edit.
- You only have the original schema: run **`schema_upgrade_only.sql`**. Replace `YOUR-EMAIL@example.com` with your own login email first (you become the admin).

Then:

1. Supabase → **SQL Editor** → paste the file → **Run**. It is safe to run twice.
2. Supabase → **Authentication → URL Configuration**: set **Site URL** to your app address (`https://YOUR-NAME.github.io/REPOSITORY/`) and add the same address under **Redirect URLs**. Without this, confirmation and reset emails send people to the wrong page.
3. Supabase → **Authentication → Sign In / Providers → Email**: keep **Confirm email** switched **on** (see "Why keep Confirm email on" below). Leave "Allow new users to sign up" **on**: the database now only accepts emails that an admin has added.
4. Upload all files in this folder to your GitHub Pages repository (same names, replace the old ones). Wait about a minute.
5. Open the site, press Ctrl+F5 (phone: close and reopen). Setup tab → **Team roles** now shows a *Login* column.

Your events, participants, Wing accounts and Excel template are untouched. People who already have a login keep working exactly as before.

## B. Brand-new live system

1. **Supabase**: create a free project at supabase.com. Note the region closest to Cambodia (Singapore).
2. **Database**: SQL Editor → paste all of `schema_full.sql`. Replace `YOUR-EMAIL@example.com` with your own login email first. **Run**.
3. **Your own login**: open the app (after step 6 below) → **Create account (first time)** with the same email as in step 2 → click the link in the confirmation email → sign in. (Or: Authentication → Users → *Add user* with that email, tick auto-confirm.)
4. **Email settings (important)**: Authentication → **URL Configuration**: set **Site URL** and **Redirect URLs** to your app address. Authentication → Email: keep **Confirm email** on. Leave "Allow new users to sign up" **on**: the database only accepts emails that an admin added in Setup, so strangers cannot register.
5. **Keys**: Project Settings → API. Copy the *Project URL* and the *anon public* key. Open `index.html` in Notepad, find the line starting `const SUPABASE_URL=` and replace the two values. (The anon key is meant to be public; the database rules protect the data.) Do not use the `service_role` key anywhere.
6. **Put it online (GitHub Pages)**: create a GitHub repository → upload every file in this folder → Settings → Pages → Branch `main`, folder `/ (root)` → Save. Your address will be `https://YOUR-NAME.github.io/REPOSITORY/`. Keep the repository **private** if your plan allows Pages for private repos; if it is public, the page is visible but sign-in is still required to see any data.
7. **First sign-in** with your email → header shows **Admin**.
8. **Setup tab → Excel template**: upload `Partner_Payment_Checking_FY26…xlsx` once. Wing accounts inside it are imported automatically.
9. **Setup tab → Bank file format**: set the columns your bank / Wing bulk upload needs, then **Save format**.
10. **Setup tab → Team roles**: add your team (next section).

## Adding team members (admin)

1. **Setup → Team roles**: type or paste one or more emails (separate with a space, comma or new line), choose **Officer** or **Admin**, click **Add / update**.
2. Tell the person to open the app link and click **Create account (first time)**: they type their email (the same one you added), choose their own password, then click the link in the confirmation email. After that they sign in normally.
3. The **Login** column shows where each person is: *Not signed up yet* → *Waiting for email confirmation* → *Last sign-in …*.
4. A person who forgets their password clicks **Forgot password** on the sign-in screen. No admin needed.

**Only admins can see this list.** Officers cannot see the team emails, in Setup or in the change log, and cannot change roles. This is enforced by the database, not just hidden on screen.

**Removing someone:** *Remove* only takes the email off the list (they can no longer create an account, and a person who already has a login stays an officer). To stop someone signing in, also delete them in Supabase → Authentication → Users.

**Why keep Confirm email on:** the list only says *which emails may register*. The confirmation email proves the person owns that inbox. Without it, a stranger who guessed a colleague's email could register first with their own password.

## Install like an app

- **Android (Chrome)**: open the site → menu ⋮ → *Install app* / *Add to Home screen*.
- **iPhone (Safari)**: Share → *Add to Home Screen*.
- **Windows / Mac (Chrome or Edge)**: install icon at the right of the address bar.

The app needs internet (the data lives in Supabase). The installed copy simply opens faster and looks like an app.

## Who can do what

| | Officer | Admin |
|---|---|---|
| Upload events, mark Checked, download Excel / bank file | yes | yes |
| Add and edit Wing accounts, fill missing accounts | yes | yes |
| Mark Paid, change a Paid event | no | yes |
| Delete events or Wing accounts | no | yes |
| Replace Excel template, set bank format | no | yes |
| See the team list and emails, add people, change roles | no | yes |
| Create own account (if an admin added the email), reset own password | yes | yes |

## Missing Wing accounts (the time-saver)

Wing accounts tab → **Find missing accounts**. The app lists every Wing # that is not yet in the list (from the file you just uploaded and from all events not yet Paid). Then:

1. **Copy numbers** → look them up in Wing in one sitting.
2. Paste the results back as two columns (Wing # and account name, one per line, straight from Excel) → **Fill names**.
3. **Save** — all accounts are added at once.

You can also type names directly in the table.

## Backup

- Monthly: Wing accounts tab → *Wing list (CSV)*; History → select all → *Raw CSV*.
- Supabase free projects pause after about a week with no activity: open the app at least weekly, or upgrade the project.

## Troubleshooting

- *Downloaded Excel opens empty, or Excel says "We found a problem with some content"* → update to the latest `index.html` (older versions could write a doubled XML header into the template's sheets). Open the downloaded file in **Excel on a computer**, click **Enable Editing**, and if Excel asks about updating links choose **Don't Update**. The names, sex, phone and Wing names are formulas that Excel fills in when the file opens; phone previews and some viewers do not calculate formulas and show them blank.
- *"Cannot read file"* when uploading the participant list → the app accepts the original export from the PAR system **and** the same file after it was opened and saved in Excel as **.xlsx**. It cannot read an old-style binary `.xls`: open it in Excel → Save As → *Excel Workbook (.xlsx)*. The file must still have the heading rows, the header row (No., Name, Wing# …) and the participant rows.
- *"This email has not been added by an admin yet"* → an admin must add that exact email in Setup → Team roles first. The same rule applies if you create a user in Supabase → Authentication → Users: add the email in Setup first.
- *Confirmation or reset email does not arrive* → check spam. Supabase's built-in email sender allows only a few emails per hour, so add people gradually, or set up your own email sender in Authentication → SMTP Settings, or create the user in Authentication → Users with auto-confirm ticked.
- *The email link opens a wrong page / localhost* → Site URL and Redirect URLs are not set (see step 2 in section A).
- *"Roles are not set up yet"* banner → the SQL step was not run.
- *Cannot sign in* → check the user exists in Authentication → Users and is confirmed.
- *Upload the Excel template first* → Setup tab, admin only.
- Changes not showing after an update → hard refresh (Ctrl+F5) or close and reopen the installed app.
