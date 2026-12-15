# פרסום קליקר: אפסטור לאייפון + הורדה למק

שני מוצרים:
- **קליקר לאייפון**: ב-App Store, חינם. Bundle ID `com.idobachar.slideclicker`.
- **קליקר למק**: אפליקציה בשורת התפריטים, ב-**Mac App Store** (חינם). רצה ב-App Sandbox ושולחת חיצים דרך הרשאת "שליטה במחשב" (`CGRequestPostEventAccess`), שמותרת ב-sandbox. Bundle ID `com.idobachar.slideclicker.mac`.
  במקביל יש גם DMG חתום ומאושר (notarized) ב-[GitHub Releases](https://github.com/idobachar/clicker/releases/latest), למי שמעדיף הורדה ישירה.

## לפני הכול (פעם אחת)

1. **מקום לאתר ולהורדה.** הכי פשוט: ריפו ב-GitHub עם GitHub Pages מתיקיית `docs/` (בשביל מדיניות הפרטיות) ו-Releases (בשביל ה-DMG).
   - לעדכן את `AppLinks.macDownload` ב-[ContentView.swift](ios-app/SlideClicker/ContentView.swift) לכתובת ההורדה האמיתית.
   - להחליף את `CONTACT_EMAIL` ב-[docs/privacy.html](docs/privacy.html) במייל לפניות.
2. **תעודת Developer ID** (בשביל המק): Xcode ← Settings ← Accounts ← Manage Certificates ← + ← *Developer ID Application*.
3. **פרופיל notarization**: ליצור סיסמה ייעודית ב-appleid.apple.com (App-Specific Passwords), ואז:
   ```bash
   xcrun notarytool store-credentials clicker-notary --apple-id <המייל של חשבון המפתחים> --team-id 6R6WU3R8XA
   ```

## המק

**Mac App Store:** ב-App Store Connect ← Apps ← + ← New App ← Platform: macOS, Bundle ID `com.idobachar.slideclicker.mac`, SKU `clicker-mac`. ואז:
```bash
./release/release-mac-appstore.sh
```
צילומי מסך מוכנים (2880×1800): `docs/screenshots/mac-*.jpg`.

**DMG להורדה ישירה** (notarization דרך חשבון Xcode, או פרופיל notarytool אם הוגדר):
```bash
./release/release-mac.sh
```
התוצאה: `ios-app/build/release-mac/Clicker-1.0.dmg`, חתום ועבר notarization. מעלים אותו ל-GitHub Releases (או לכל אתר).

## האייפון

1. ב-[App Store Connect](https://appstoreconnect.apple.com) ← Apps ← + ← New App:
   - Platform: iOS · Name: למשל "קליקר – שלט למצגות" (חייב להיות פנוי) · Primary language: Hebrew
   - Bundle ID: `com.idobachar.slideclicker` · SKU: `clicker-ios`
2. מעלים בנייה:
   ```bash
   ./release/release-ios.sh
   ```
3. בודקים ב-TestFlight על האייפון שלך (מול DMG המק החתום).
4. ממלאים את דף האפליקציה (טקסטים מוכנים בהמשך), ואז Add for Review ← Submit.

### מה למלא ב-App Store Connect
- **Privacy Policy URL**: הכתובת של `docs/privacy.html` ב-GitHub Pages.
- **App Privacy**: Data Not Collected.
- **Category**: Productivity. **Price**: Free. **Age rating**: 4+.
- **Screenshots**: מוכנים ב-`docs/screenshots/iphone-*.png` (6.9", 1320×2868).
- **App Review notes** (חשוב, כי הבודקים צריכים את המק):
  > This app is a remote for presentations and needs the free companion Mac app, downloadable at <URL>.
  > To test: install the Mac app, grant Accessibility, open any slideshow (e.g. Keynote/Google Slides in full screen). On the iPhone choose the Mac and type the 6‑digit code shown on the Mac. Next/Previous send Right/Left arrow keys.
  > Volume-button control is optional, off by default, enabled only by the user in Settings, and only active while the app is open and connected. Buttons return to normal volume control when the app leaves the foreground.
  > A demo video is attached.

  כדאי לצרף סרטון קצר (30 שניות) שמראה את כל התהליך, כי זה מקצר מאוד את הבדיקה.

### טקסט לדף בחנות (עברית)
**כותרת משנה:** העבירו שקופיות מהאייפון

**תיאור:**
> קליקר הופך את האייפון לשלט למצגות במק.
> • כפתורים גדולים להבא ולקודם, עם רטט על כל לחיצה
> • אפשר להפעיל גם שליטה בכפתורי הווליום
> • מצב כיס: מסך כהה, וממשיכים להעביר שקופיות בלי להסתכל
> • עובד עם Keynote, PowerPoint, Google Slides, PDF וכל מצגת שמגיבה לחיצים
> • מתחבר דרך הרשת המקומית, בלי חשבון ובלי אינטרנט
> • הצמדה מאובטחת עם קוד, כך שרק האייפון שלכם שולט במצגת
>
> צריך את אפליקציית "קליקר למק", חינם להורדה: <URL>

**מילות מפתח:** מצגת,שקופיות,שלט,קליקר,keynote,powerpoint,הרצאה,presenter,remote,slides

## גרסה 1.1: מצביע לייזר
בניות 1.1 (3) של שתי האפליקציות הועלו ל-App Store Connect. מגישים אותן לבדיקה רק אחרי ש-1.0 אושרה.
צילומי מסך מעודכנים: `docs/screenshots/iphone-1…5-*.png` (עיצוב Liquid Glass, iphone-4 = לייזר), `mac-1.jpg`…`mac-3.jpg` (mac-2 מראה את הלייזר).
אחרי שהגרסה יוצאת: למזג ל-main כדי שהאתר יציג את הלייזר.

**מה חדש (iPhone):**
> חדש: מצביע לייזר! מחזיקים את כפתור "לייזר", מכוונים את האייפון אל המסך, ונקודה אדומה זוהרת זזה על השקופית במק. בהגדרות: רגישות ומצב מכויל. צריך את "קליקר למק" בגרסה 1.1 ומעלה.

**מה חדש (Mac):**
> חדש: מצביע לייזר מהאייפון. נקודה אדומה מופיעה מעל המצגת, גם במסך מלא ובמקרן. אפשר לבחור על איזה מסך היא תופיע, או לכבות אותה מהתפריט.

**שורה נוספת לתיאור בחנות (אחרי "כפתורים גדולים"):**
> • מצביע לייזר: מכוונים את האייפון ונקודה אדומה מופיעה על המסך

**תוספת ל-App Review notes:**
> Laser pointer (new in 1.1): hold the red "Laser" button on the iPhone and move the phone; a red dot is drawn on the Mac in a click-through overlay window above the slideshow. It uses Core Motion (no camera, no location) and does not move the system cursor. Requires the Mac app 1.1.

## גרסה 1.2: תנועות ידיים
**14.12:** בנייה 7 של שתי האפליקציות הועלתה. אייפון 1.2 הוגש לבדיקה (קישורי החנות תוקנו, צילום מסך 6 = תנועות ידיים). DMG 1.2 ב-GitHub Releases. מק 1.2 יוגש ברגע שמק 1.1 יאושר (אי אפשר לפתוח גרסה חדשה בזמן שגרסה בבדיקה).
הסקריפטים ב-`release/` משתמשים במפתח ה-API של App Store Connect (`~/.appstoreconnect/private_keys/AuthKey_<ID>.p8`) כשהוא קיים, להעלאה ול-notarization.

**מה כבר נבדק (8.12, iPhone 17 Pro, מצלמה קדמית, מרחק קצר):** המצלמה והזיהוי עובדים (15 פריימים בשנייה, המרצה מזוהה), החלקות ימינה שולחות "הבא". הבעיה שנמצאה: היד שחוזרת אחרי החלקה, אחרי שיצאה מהתמונה לשנייה־שתיים, שלחה "הקודם". תוקן, וההקלטה נשמרה כבדיקה (`Tests/recordings/real-front-camera-…json`).

לפני שמגישים:
1. לבדוק באולם: טווח זיהוי ב-2, 4 ו-6 מטר, באור רגיל ובחושך, עם המצלמה האחורית (כפתור "נתונים" על המסך). לבדוק גם החלקות שמאלה ("הקודם") ודיבור רגיל עם הידיים.
2. להקליט כמה הרצאות לדוגמה (כפתור "הקלטה" על המסך, רק נקודות שלד; אפשר למשוך את הקבצים בכבל: `xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.idobachar.slideclicker --source Documents …`), להריץ `ios-app/Tests/replay.sh <קובץ>`, ולכוונן ספים. הקלטה טובה עם `expected` נכנסת ל-`ios-app/Tests/recordings/` כבדיקה.
3. להעלות `MARKETING_VERSION` ל-1.2 ואת `CURRENT_PROJECT_VERSION`, ולשחרר את שתי האפליקציות. האייפון עובד גם מול מק 1.1, אבל ההודעה על המסך מופיעה רק מגרסה 1.2 של המק.
4. **קישורים בדף החנות של האייפון:** Support URL ו-Marketing URL בגרסה החדשה, ו-Privacy Policy ב-App Information, צריכים להיות `https://idobachar.github.io/clicker/` (ו-`…/privacy.html`). בגרסה 1.1 הם מפנים ל-`idobachartau.github.io`, שעובד רק בזכות ריפו ההפניה `idobacharTAU/clicker`. **15.12:** אייפון 1.2 באוויר עם הכתובות החדשות, ושתי האפליקציות כבר לא מפנות ל-`idobachartau.github.io`. אפשר למחוק את ריפו ההפניה (צריך הרשאת `delete_repo` לחשבון `idobacharTAU`).
5. צילום מסך חדש למסך התנועות (`-demoGestures YES` בבניית Debug מציג מרצה מדומה), ורק אחרי השחרור: כרטיס באתר.

**מה חדש (iPhone):**
> חדש: שליטה בתנועות ידיים (בטא). מעמידים את האייפון בצד כשהמצלמה מכוונת אליכם, ומחליקים יד באוויר ימינה לשקופית הבאה או שמאלה לקודמת. הזיהוי רץ רק על האייפון: שום תמונה לא נשמרת ולא נשלחת. רק המרצה נחשב, לא הקהל.

**מה חדש (Mac):**
> חדש: כשמחליפים שקופית בתנועת יד מהאייפון, מופיע לרגע סימן קטן בתחתית המסך כדי שתדעו שהתנועה נקלטה. אפשר לכבות אותו בחלון של קליקר.

**שורה נוספת לתיאור בחנות:**
> • תנועות ידיים: האייפון עומד בצד ומחליף שקופית בהחלקת יד באוויר, בלי להחזיק כלום

**App Privacy:** נשאר "Data Not Collected". המצלמה מנותחת על המכשיר ולא נאסף ממנה מידע.

**תוספת ל-App Review notes:**
> Hand gestures (new in 1.2, beta): Settings → "Hand gesture control", or the ✋ button. The iPhone stands to the side with the camera on the presenter. Apple's Vision body-pose detection runs on-device; a quick sideways hand swipe in front of the body sends "next" (toward the presenter's right) or "previous" (toward the left) to the paired Mac over the local network, exactly like a button tap. Frames are analysed in memory and discarded; no photo, video or pose data is recorded or sent. The optional "Record poses" item saves skeleton points only (no images) to the app's own Documents folder, for the user to share if they choose. To try it without a second person: stand 2 m from the iPhone and sweep one hand quickly sideways at chest height.

## גרסה 1.2.1: דף חנות באנגלית
**15.12:** האפליקציה זמינה ב-174 מדינות, אבל דף החנות והאתר היו רק בעברית, כך שמי שמחפש באנגלית לא מוצא אותה. אין שינוי קוד, רק `MARKETING_VERSION` 1.2.1 ובנייה 8 (אי אפשר לפתוח גרסה חדשה בחנות בלי בנייה חדשה).
- **אייפון 1.2.1:** נוספה לוקליזציה `en-US`: השם "Clicker: Presentation Remote" (השם עם המקף תפוס בחשבון אחר), כותרת משנה, תיאור, מילות מפתח וצילומי מסך באנגלית (`docs/screenshots/en/`, מוקטנים ל-1206×2622 לתא `APP_IPHONE_61`).
- **מק 1.2:** הסקריפט שמגיש אותה אוטומטית (`~/.appstoreconnect/clicker/mac12.py`) מוסיף גם `en-US` ("Clicker for Mac – Slide Remote"). צילומי המסך של המק נשארים בעברית עד שיהיו באנגלית (החנות מציגה את צילומי השפה הראשית).
- **אתר:** דף באנגלית ב-`docs/en/`, מתג שפה בשני הדפים, וכרטיס תנועות ידיים. כפתור המק מוביל ל-DMG עד שמק 1.1 תאושר. **כשהיא מאושרת:** להחזיר אותו ל-`https://apps.apple.com/app/id6843951250` בשני הדפים.
- **צילומי מסך באנגלית:** שפת הסימולטור באנגלית (`simctl spawn … defaults write -g AppleLanguages -array en`, ואז reboot), אפליקציית המק ב-Debug עם `--args -demoServiceName "MacBook Pro" -demoPairingCode 482916`, ואפליקציית האייפון עם `-appLanguage en -demoPairCode 482916` להצמדה. אחר כך `-demoLaser YES -demoTimer YES`, ‏`-demoPointing YES` או `-demoGestures YES`. הקלדה בשדה הקוד דרך הסימולטור לא שולחת אותו, ולכן צריך את `-demoPairCode`.

## עדכון גרסה
מעלים את `CURRENT_PROJECT_VERSION` ב-[project.yml](ios-app/project.yml) (ואת `MARKETING_VERSION` לגרסה חדשה), ומריצים שוב את שני הסקריפטים.

## הגרסה האישית שלך
`./install-iphone.sh` ממשיך להתקין אצלך גרסה עם מצב "גם כשנעול" (אודיו שקט ברקע). המצב הזה **לא** נכנס לבניית האפסטור, ו-`release-ios.sh` עוצר אם הוא מוצא אותו.
