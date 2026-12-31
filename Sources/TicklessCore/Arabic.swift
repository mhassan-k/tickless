/// Tickless in Arabic, keyed by the English text. `{1}` and `{2}` are the values put in, and may
/// come in another order than in English. Names of macOS settings are the ones macOS itself uses.
enum Arabic {
    /// A counted noun: one, two, three to ten, eleven to ninety-nine, and hundreds.
    static func form(_ noun: L10n.Noun, _ form: L10n.PluralForm) -> String {
        let f: (one: String, two: String, few: String, many: String, other: String)
        switch noun {
        case .minutes: f = ("دقيقة واحدة", "دقيقتان", "{1} دقائق", "{1} دقيقة", "{1} دقيقة")
        case .projects: f = ("مشروع واحد", "مشروعان", "{1} مشاريع", "{1} مشروعًا", "{1} مشروع")
        case .rules: f = ("قاعدة واحدة", "قاعدتان", "{1} قواعد", "{1} قاعدة", "{1} قاعدة")
        case .apps: f = ("تطبيق واحد", "تطبيقان", "{1} تطبيقات", "{1} تطبيقًا", "{1} تطبيق")
        case .websites: f = ("موقع واحد", "موقعان", "{1} مواقع", "{1} موقعًا", "{1} موقع")
        case .pages: f = ("صفحة واحدة", "صفحتان", "{1} صفحات", "{1} صفحة", "{1} صفحة")
        case .windows: f = ("نافذة واحدة", "نافذتان", "{1} نوافذ", "{1} نافذة", "{1} نافذة")
        case .records: f = ("سجل واحد", "سجلان", "{1} سجلات", "{1} سجلًا", "{1} سجل")
        case .entries: f = ("إدخال واحد", "إدخالان", "{1} إدخالات", "{1} إدخالًا", "{1} إدخال")
        case .activities: f = ("نشاط واحد", "نشاطان", "{1} أنشطة", "{1} نشاطًا", "{1} نشاط")
        case .rounds: f = ("جولة واحدة", "جولتان", "{1} جولات", "{1} جولة", "{1} جولة")
        case .switches: f = ("تنقّل واحد", "تنقّلان", "{1} تنقّلات", "{1} تنقّلًا", "{1} تنقّل")
        case .tools: f = ("أداة واحدة", "أداتان", "{1} أدوات", "{1} أداة", "{1} أداة")
        case .shorterItems:
            f = ("عنصر واحد أقصر", "عنصران أقصر", "{1} عناصر أقصر", "{1} عنصرًا أقصر", "{1} عنصر أقصر")
        }
        switch form {
        case .one: return f.one
        case .two: return f.two
        case .few: return f.few
        case .many: return f.many
        case .other: return f.other
        }
    }

    static let table: [String: String] = [
        // MARK: Screens
        "Timeline": "المخطط الزمني",
        "Focus": "التركيز",
        "Activities": "الأنشطة",
        "Reports": "التقارير",
        "Time Entries": "إدخالات الوقت",
        "Ask": "اسأل",
        "Projects & Rules": "المشاريع والقواعد",
        "Integrations": "التكاملات",
        "Privacy & Settings": "الخصوصية والإعدادات",
        "Set up": "الإعداد",

        // MARK: Words used in many places
        "OK": "موافق",
        "Cancel": "إلغاء",
        "Save": "حفظ",
        "Delete": "حذف",
        "Done": "تم",
        "Add": "إضافة",
        "Edit…": "تعديل…",
        "Remove": "إزالة",
        "Copy": "نسخ",
        "Copied": "تم النسخ",
        "Send": "إرسال",
        "Stop": "إيقاف",
        "On": "مفعّل",
        "Off": "معطّل",
        "None": "بدون",
        "Nothing": "لا شيء",
        "Total": "الإجمالي",
        "Something went wrong": "حدث خطأ ما",
        "Show in Finder": "إظهار في Finder",
        "Export CSV…": "تصدير CSV…",
        "Unassigned": "غير مصنّف",
        "Untitled": "بدون عنوان",
        "{1} to {2}": "{1} إلى {2}",
        "{1} h": "{1} س",
        "{1}h": "{1} س",

        // MARK: Labels kept in models
        "Anything": "أي شيء",
        "App": "التطبيق",
        "Window title": "عنوان النافذة",
        "URL": "عنوان الموقع",
        "File path": "مسار الملف",
        "Website": "الموقع",
        "Keyword": "كلمة مفتاحية",
        "Undetermined": "غير محدد",
        "Not billable": "غير قابل للفوترة",
        "Billable": "قابل للفوترة",
        "Billed": "تمت الفوترة",
        "Paid": "مدفوع",
        "Short break": "استراحة قصيرة",
        "Long break": "استراحة طويلة",
        "Something is wrong": "هناك مشكلة",
        "An idea": "فكرة",
        "Something else": "شيء آخر",
        "On this Mac": "على هذا الـ Mac",
        "{1}, with your own key": "{1} بمفتاحك الخاص",

        // MARK: Appearance and language
        "Appearance and language": "المظهر واللغة",
        "Appearance": "المظهر",
        "Language": "اللغة",
        "System": "حسب النظام",
        "Light": "فاتح",
        "Dark": "داكن",
        "The menus, window buttons and save window change the next time you open Tickless.":
            "تتغيّر القوائم وأزرار النافذة ونافذة الحفظ عند فتح Tickless في المرة القادمة.",

        // MARK: Menu bar and tracker state
        "Tracked today": "المسجّل اليوم",
        "Resume tracking": "استئناف التتبّع",
        "Pause tracking": "إيقاف التتبّع مؤقتًا",
        "Open Tickless": "فتح Tickless",
        "Quit Tickless": "إنهاء Tickless",
        "Send feedback…": "إرسال ملاحظات…",
        "Send Feedback…": "إرسال ملاحظات…",
        "Report a problem…": "الإبلاغ عن مشكلة…",
        "Report a Problem…": "الإبلاغ عن مشكلة…",
        "Starting": "جارٍ البدء",
        "Getting ready": "يجري التحضير",
        "Recording": "يسجّل الآن",
        "Idle": "خامل",
        "Not counting": "لا يُحتسب الوقت",
        "Until you are back": "حتى تعود",
        "Paused": "متوقف مؤقتًا",
        "Nothing is being recorded": "لا يُسجَّل أي شيء",
        "Asleep": "في وضع السكون",
        "Screen locked or asleep": "الشاشة مقفلة أو في وضع السكون",
        "Not recorded": "غير مسجّل",
        "On your never-track list": "ضمن قائمة عدم التتبّع",
        "Private browsing window": "نافذة تصفّح خاص",
        "Today": "اليوم",

        // MARK: Accessibility notice
        "Turn on Tickless in the Accessibility list that just opened.":
            "فعّل Tickless في قائمة تسهيلات الاستخدام التي فُتحت للتو.",
        "Tickless is recording which app is in front, but not window titles, tabs or documents.":
            "يسجّل Tickless التطبيق الذي تستخدمه، لكن دون عناوين النوافذ أو علامات التبويب أو المستندات.",
        "This notice disappears by itself as soon as the switch is on. If Tickless is missing from the list, press Ask again.":
            "يختفي هذا التنبيه تلقائيًا بمجرد تفعيل المفتاح. إذا لم تجد Tickless في القائمة، فاضغط «اطلب مجددًا».",
        "Allow Accessibility once to capture those too. Everything stays on this Mac.":
            "اسمح بتسهيلات الاستخدام مرة واحدة لتسجيلها أيضًا. يبقى كل شيء على هذا الـ Mac.",
        "Ask again": "اطلب مجددًا",
        "Allow…": "السماح…",

        // MARK: Timeline
        "Previous day": "اليوم السابق",
        "Next day": "اليوم التالي",
        "Add entry": "إضافة إدخال",
        "Productivity {1}": "الإنتاجية {1}",
        "{1} filed under projects": "{1} مصنّف ضمن مشاريع",
        "Project": "المشروع",
        "Other apps": "تطبيقات أخرى",
        "Focus rounds from the Focus timer": "جولات التركيز من مؤقّت التركيز",
        "Colour by": "التلوين حسب",
        "Colour the timeline by app or by project": "تلوين المخطط الزمني حسب التطبيق أو المشروع",
        "Zoom out": "تصغير",
        "Zoom out (⌘−)": "تصغير (⌘−)",
        "Zoom in": "تكبير",
        "Zoom in (⌘+). Pinch on the trackpad to zoom where the pointer is.":
            "تكبير (⌘+). باعد بين إصبعين على لوحة التعقّب للتكبير عند موضع المؤشر.",
        "Fit": "ملاءمة",
        "Show the whole day (⌘0)": "إظهار اليوم كاملًا (⌘0)",
        "Tracked automatically": "مسجّل تلقائيًا",
        "Everything tracked on this day is ignored.": "تم تجاهل كل ما سُجّل في هذا اليوم.",
        "Nothing yet. Keep working: Tickless records what is in front and groups it here.":
            "لا شيء بعد. واصل عملك: يسجّل Tickless ما تعمل عليه ويجمّعه هنا.",
        "Nothing was tracked on this day.": "لم يُسجَّل شيء في هذا اليوم.",
        "1 stretch under a minute is not listed. It still counts in totals.":
            "هناك فترة واحدة أقصر من دقيقة غير معروضة، لكنها محسوبة في الإجمالي.",
        "{1} stretches under a minute are not listed. They still count in totals.":
            "عدد الفترات الأقصر من دقيقة وغير المعروضة: {1}، لكنها محسوبة في الإجمالي.",
        "Under a minute ignored on this day. It is left out of every total and report.":
            "تم تجاهل أقل من دقيقة في هذا اليوم. لا تدخل في أي إجمالي أو تقرير.",
        "{1} ignored on this day. It is left out of every total and report.":
            "تم تجاهل {1} في هذا اليوم. لا تدخل في أي إجمالي أو تقرير.",
        "Restore": "استعادة",
        "Count the ignored time again": "احتساب الوقت المتجاهَل من جديد",
        "Time entries": "إدخالات الوقت",
        "Entries are time you file deliberately: a meeting away from the Mac, or tracked work you want to bill. Drag across the timeline to add one.":
            "الإدخالات وقت تسجّله بنفسك: اجتماع بعيدًا عن الـ Mac، أو عمل مسجّل تريد فوترته. اسحب على المخطط الزمني لإضافة إدخال.",
        "Recap": "موجز اليوم",
        "Recap this day": "كتابة موجز لليوم",
        "Write again": "إعادة الكتابة",
        "Writing…": "تجري الكتابة…",
        "A short account of this day for a standup note, written on this Mac.":
            "موجز قصير لهذا اليوم يصلح لاجتماع الفريق، يُكتب على هذا الـ Mac.",
        "A short account of this day for a standup note, written by {1} with your key when you press the button.":
            "موجز قصير لهذا اليوم يصلح لاجتماع الفريق، يكتبه {1} بمفتاحك عند الضغط على الزر.",
        "File this block under a project": "تصنيف هذه الفترة ضمن مشروع",
        "Hide what was in front": "إخفاء التفاصيل",
        "Show the windows and tabs in this block": "إظهار النوافذ وعلامات التبويب في هذه الفترة",
        "Hide details": "إخفاء التفاصيل",
        "Show details": "إظهار التفاصيل",
        "Ignore": "تجاهل",
        "Leave this stretch out of your totals and reports. You can restore it from this day.":
            "استبعاد هذه الفترة من الإجمالي والتقارير. يمكنك استعادتها من صفحة هذا اليوم.",
        "Create entry": "إنشاء إدخال",
        "…and {1}": "…و{1}",
        "New entry {1} – {2} · {3}": "إدخال جديد {1} – {2} · {3}",
        "Drag across the timeline to add time by hand, for a meeting or anything away from the Mac.":
            "اسحب على المخطط الزمني لإضافة وقت يدويًا، لاجتماع أو لأي شيء بعيدًا عن الـ Mac.",
        "Entry: {1}": "إدخال: {1}",
        "nothing tracked": "لا شيء مسجّل",
        "filed by hand": "مصنّف يدويًا",
        "filed by a rule": "مصنّف بقاعدة",

        // MARK: Focus
        "Tickless keeps tracking either way. The timer marks the stretch you mean to focus.":
            "يواصل Tickless التتبّع في كل الأحوال. المؤقّت يحدّد الفترة التي تنوي التركيز فيها.",
        "{1} · paused": "{1} · متوقف مؤقتًا",
        "Resume": "استئناف",
        "Pause": "إيقاف مؤقت",
        "Skip break": "تخطّي الاستراحة",
        "Stop this round": "إيقاف هذه الجولة",
        "Round length: {1}": "مدة الجولة: {1}",
        "Start focus": "بدء التركيز",
        "Ready to focus": "جاهز للتركيز",
        "Focusing": "في وضع التركيز",
        "On a break": "في استراحة",
        "Next round · {1}": "الجولة التالية · {1}",
        "{1} left": "متبقٍّ {1}",
        "Paused. The countdown waits for you.": "متوقف مؤقتًا. العدّ التنازلي بانتظارك.",
        "Ends at {1}": "تنتهي الساعة {1}",
        "Step away from the screen. Back at {1}.": "ابتعد قليلًا عن الشاشة. العودة الساعة {1}.",
        "What will you work on?": "على ماذا ستعمل؟",
        "Take a break": "أخذ استراحة",
        "5 more minutes": "5 دقائق إضافية",
        "Tickless is recording this round.": "يسجّل Tickless هذه الجولة.",
        "So far: mostly {1}, {2} · {3}": "حتى الآن: غالبًا {1}، {2} · {3}",
        "Focus today": "التركيز اليوم",
        "Rounds finished": "جولات مكتملة",
        "Stopped early": "أُوقفت مبكرًا",
        "In the main app": "في التطبيق الأساسي",
        "This week": "هذا الأسبوع",
        "Lengths": "المُدد",
        "Long break after": "استراحة طويلة بعد",
        "Start breaks by themselves": "بدء الاستراحات تلقائيًا",
        "Start the next round by itself": "بدء الجولة التالية تلقائيًا",
        "Play a sound at the end": "تشغيل صوت عند الانتهاء",
        "Today's rounds": "جولات اليوم",
        "Where each round went, from what Tickless recorded": "أين ذهبت كل جولة، بحسب ما سجّله Tickless",
        "No rounds yet today. Start one above, and Tickless will show where the time went.":
            "لا جولات اليوم بعد. ابدأ جولة من الأعلى، وسيُظهر Tickless أين ذهب الوقت.",
        "Focus round": "جولة تركيز",
        "Stopped": "متوقفة",
        "Delete this round": "حذف هذه الجولة",
        "Nothing was recorded during this round": "لم يُسجَّل شيء خلال هذه الجولة",
        "Mostly {1}, {2}": "غالبًا {1}، {2}",
        "{1} away": "{1} بعيدًا",
        "Round {1} of {2}": "الجولة {1} من {2}",
        "Focus round done": "انتهت جولة التركيز",
        "{1} of focus. Time for a long break.": "{1} من التركيز. حان وقت استراحة طويلة.",
        "{1} of focus. Time for a short break.": "{1} من التركيز. حان وقت استراحة قصيرة.",
        "Break over": "انتهت الاستراحة",
        "Ready for the next round when you are.": "الجولة التالية بانتظارك متى كنت مستعدًا.",

        // MARK: Activities
        "By category": "حسب الفئة",
        "By app": "حسب التطبيق",
        "No window title": "بدون عنوان نافذة",
        "Grouping": "التجميع",
        "Search apps, titles and addresses": "بحث في التطبيقات والعناوين",
        "Clear search": "مسح البحث",
        "Nothing tracked in this period": "لا شيء مسجّل في هذه الفترة",
        "No matches": "لا نتائج",
        "Activity appears here on its own as you use your Mac.": "يظهر النشاط هنا تلقائيًا أثناء استخدامك للـ Mac.",
        "Nothing captured in this period matches “{1}”.": "لا شيء مسجّل في هذه الفترة يطابق «{1}».",
        "Websites": "المواقع",
        "Applications": "التطبيقات",
        "Windows and documents": "النوافذ والمستندات",
        "Keywords": "الكلمات المفتاحية",
        "Keywords come from window titles and page addresses.":
            "تُستخرج الكلمات المفتاحية من عناوين النوافذ وعناوين الصفحات.",
        "Delete this activity from your history?": "هل تريد حذف هذا النشاط من السجل؟",
        "Delete {1}": "حذف {1}",
        "“{1}” will be removed from this period. This cannot be undone.":
            "سيُزال «{1}» من هذه الفترة. لا يمكن التراجع عن ذلك.",
        "{1} in {2}": "{1} · {2}",
        "{1} in {2} and {3}": "{1} · {2} · {3}",
        "No page addresses in this period. Tickless asks each browser once for the tab in front; check Privacy & Settings if you turned one down.":
            "لا عناوين صفحات في هذه الفترة. يطلب Tickless من كل متصفّح مرة واحدة معرفة علامة التبويب المفتوحة؛ راجع «الخصوصية والإعدادات» إذا رفضت أحدها.",
        "No window titles in this period.": "لا عناوين نوافذ في هذه الفترة.",
        "Window titles and documents need Accessibility. Allow it in the notice at the top.":
            "تحتاج عناوين النوافذ والمستندات إلى تسهيلات الاستخدام. اسمح بها من التنبيه في الأعلى.",
        "Show fewer": "عرض أقل",
        "Show all {1}": "عرض الكل ({1})",
        "File under a project, make a rule, or stop tracking": "تصنيف ضمن مشروع أو إنشاء قاعدة أو إيقاف التتبّع",
        "Actions for {1}": "إجراءات {1}",
        "File under": "تصنيف ضمن",
        "File all under": "تصنيف الكل ضمن",
        "Let rules decide": "ترك القرار للقواعد",
        "Always file {1} under…": "تصنيف {1} دائمًا ضمن…",
        "Always file “{1}” under…": "تصنيف «{1}» دائمًا ضمن…",
        "Never track {1}": "عدم تتبّع {1} أبدًا",
        "New rule from this title…": "قاعدة جديدة من هذا العنوان…",
        "New rule for {1}…": "قاعدة جديدة لـ {1}…",
        "New rule for this folder…": "قاعدة جديدة لهذا المجلد…",
        "Show what is behind this": "إظهار ما وراء ذلك",
        "Delete from history…": "حذف من السجل…",

        // MARK: Reports
        "Reports fill in on their own once there is activity to show.": "تمتلئ التقارير تلقائيًا بمجرد وجود نشاط لعرضه.",
        "Summary": "الملخّص",
        "See what will be sent": "معاينة ما سيُرسل",
        "Write summary": "كتابة ملخّص",
        "A short account of this period, written on this Mac. Nothing is sent anywhere.":
            "ملخّص قصير لهذه الفترة يُكتب على هذا الـ Mac. لا يُرسل شيء إلى أي مكان.",
        "A short account of this period, written by {1} with your own key. Only the table you can preview is sent.":
            "ملخّص قصير لهذه الفترة يكتبه {1} بمفتاحك الخاص. لا يُرسل إلا الجدول الذي يمكنك معاينته.",
        "Questions about this period go to Ask Tickless.": "الأسئلة عن هذه الفترة تُطرح في «اسأل Tickless».",
        "Ask about today": "اسأل عن اليوم",
        "Ask about this period": "اسأل عن هذه الفترة",
        "What stands out about my time on {1}?": "ما اللافت في وقتي يوم {1}؟",
        "What stands out about my time from {1} to {2}?": "ما اللافت في وقتي من {1} إلى {2}؟",
        "the model on this Mac": "النموذج الموجود على هذا الـ Mac",
        "Written {1} by {2}": "كُتب {1} بواسطة {2}",
        "Tracked": "المسجّل",
        "{1} per active day": "{1} لكل يوم نشط",
        "Filed under projects": "مصنّف ضمن مشاريع",
        "{1} unassigned": "{1} غير مصنّف",
        "Productivity": "الإنتاجية",
        "productivity {1}": "الإنتاجية {1}",
        "Needs time filed under projects": "تتطلّب وقتًا مصنّفًا ضمن مشاريع",
        "Weighted by project ratings": "بحسب تقييم المشاريع",
        "From time entries": "من إدخالات الوقت",
        "{1} tracked automatically": "{1} مسجّل تلقائيًا",
        "Other projects": "مشاريع أخرى",
        "Hours per day": "الساعات في اليوم",
        "Time of day": "أوقات اليوم",
        "Days of the week": "أيام الأسبوع",
        "Busiest {1} · {2}": "الأكثر نشاطًا {1} · {2}",
        "Choose seven days or more to compare weekdays.": "اختر سبعة أيام أو أكثر لمقارنة أيام الأسبوع.",
        "By project": "حسب المشروع",
        "A project's time includes its sub-projects.": "يشمل وقت المشروع مشاريعه الفرعية.",
        "Most used apps": "التطبيقات الأكثر استخدامًا",
        "Only time entries in this period.": "لا يوجد في هذه الفترة سوى إدخالات الوقت.",
        "This stays on your Mac. The model built into macOS reads it.":
            "يبقى هذا على الـ Mac. يقرؤه النموذج المدمج في macOS.",
        "This is sent to the {1} API ({2}) when you press Write summary. Nothing else is sent.":
            "يُرسل هذا إلى واجهة {1} البرمجية ({2}) عند الضغط على «كتابة ملخّص». لا يُرسل أي شيء آخر.",
        "What will be sent": "ما سيُرسل",
        "Instructions": "التعليمات",
        "Your time": "وقتك",
        "Addresses are cut to the site name. File paths are cut to the file name.":
            "تُختصر عناوين الصفحات إلى اسم الموقع، ومسارات الملفات إلى اسم الملف.",

        // MARK: Periods
        "Yesterday": "أمس",
        "Last 7 days": "آخر 7 أيام",
        "This month": "هذا الشهر",
        "Last month": "الشهر الماضي",
        "Custom": "مخصّص",
        "Period": "الفترة",
        "From": "من",
        "to": "إلى",
        "To": "إلى",

        // MARK: Time entries
        "New time entry": "إدخال وقت جديد",
        "Edit time entry": "تعديل إدخال الوقت",
        "New entry": "إدخال جديد",
        "What was this time for?": "فيمَ كان هذا الوقت؟",
        "Title": "العنوان",
        "Start": "البداية",
        "End": "النهاية",
        "Duration": "المدة",
        "End must be after start": "يجب أن تكون النهاية بعد البداية",
        "Billing": "الفوترة",
        "Notes": "ملاحظات",
        "Drafting…": "تجري الصياغة…",
        "Draft notes": "صياغة ملاحظات",
        "From the activity recorded during this entry.": "من النشاط المسجّل خلال هذا الإدخال.",
        "Status": "الحالة",
        "All statuses": "كل الحالات",
        "Set status": "تعيين الحالة",
        "Rounding": "التقريب",
        "No rounding": "بدون تقريب",
        "Round up to {1}": "تقريب لأعلى إلى {1}",
        "No time entries in this period": "لا إدخالات وقت في هذه الفترة",
        "No entries with this status": "لا إدخالات بهذه الحالة",
        "Create entries from tracked blocks on the Timeline, or add one by hand. Each entry carries a billing status you can update in bulk here.":
            "أنشئ إدخالات من الفترات المسجّلة في المخطط الزمني، أو أضف إدخالًا يدويًا. لكل إدخال حالة فوترة يمكنك تحديثها هنا دفعة واحدة.",
        "Date": "التاريخ",
        "Time": "الوقت",
        "Hours": "الساعات",
        "Amount": "المبلغ",
        "Delete entry": "حذف الإدخال",
        "Delete this entry?": "هل تريد حذف هذا الإدخال؟",
        "Delete {1}?": "هل تريد حذف {1}؟",
        "Undo": "تراجع",
        "Quick bar": "الشريط السريع",
        "Quick add…": "إضافة سريعة…",
        "Shortcut": "الاختصار",
        "Acme call 2-3pm": "مكالمة Acme من 2 إلى 3",
        "Add time, or change the last entry: “make it 30 minutes”, “move it to Acme”, “delete it”.":
            "أضف وقتًا، أو غيّر آخر إدخال: «اجعله 30 دقيقة» أو «انقله إلى Acme» أو «احذفه».",
        "Not sure what this means. Try a line such as “Acme call 2-3pm” or “Standup 30m”.":
            "المعنى غير واضح. جرّب سطرًا مثل «مكالمة Acme من 2 إلى 3» أو «اجتماع 30 دقيقة».",
        "Tickless could not save this. Press Return to try again.": "تعذّر على Tickless حفظ هذا. اضغط Return للمحاولة مرة أخرى.",
        "Delete this round?": "هل تريد حذف هذه الجولة؟",
        "These times do not fit together. Check the start and the end.": "هذه الأوقات غير متوافقة. تحقق من البداية والنهاية.",
        "There is no recent entry to change": "لا يوجد إدخال حديث لتغييره",
        "No project is called “{1}”": "لا يوجد مشروع باسم «{1}»",
        "Which project?": "أي مشروع؟",
        "Return adds this entry": "اضغط Return لإضافة هذا الإدخال",
        "Return saves this change": "اضغط Return لحفظ هذا التغيير",
        "Return deletes this entry": "اضغط Return لحذف هذا الإدخال",
        "Delete this entry? Press Return again.": "هل تريد حذف هذا الإدخال؟ اضغط Return مرة أخرى.",
        "Return starts a focus round": "اضغط Return لبدء جولة تركيز",
        "A focus round is already running": "توجد جولة تركيز جارية بالفعل",
        "Return pauses tracking": "اضغط Return لإيقاف التتبع مؤقتًا",
        "Return resumes tracking": "اضغط Return لاستئناف التتبع",
        "Becomes": "يصبح",
        "No change": "لا تغيير",
        "Another app is using this shortcut. Pick a different one.": "يستخدم تطبيق آخر هذا الاختصار. اختر غيره.",
        "Opens one line over any app to add or change time, such as “Acme call 2-3pm”. It is read on this Mac and sent nowhere.":
            "يفتح سطرًا واحدًا فوق أي تطبيق لإضافة الوقت أو تغييره، مثل «مكالمة Acme من 2 إلى 3». يُقرأ على هذا الـ Mac ولا يُرسل إلى أي مكان.",
        "Rename": "إعادة تسمية",
        "Start 5 minutes earlier": "البدء قبل ذلك بخمس دقائق",
        "Start 5 minutes later": "البدء بعد ذلك بخمس دقائق",
        "End 5 minutes earlier": "الانتهاء قبل ذلك بخمس دقائق",
        "End 5 minutes later": "الانتهاء بعد ذلك بخمس دقائق",
        "Redo": "إعادة",
        "This was changed since, so it can no longer be undone.": "تغيّر هذا بعد ذلك، لذا لم يعد التراجع عنه ممكنًا.",
        "{1} of {2} selected": "تم تحديد {1} من {2}",

        // MARK: Projects and rules
        "New project": "مشروع جديد",
        "New sub-project of {1}": "مشروع فرعي جديد ضمن {1}",
        "Choose a project": "اختر مشروعًا",
        "Projects sort your time. Give each one rules and Tickless files matching activity on its own.":
            "المشاريع ترتّب وقتك. أضف قواعد لكل مشروع وسيصنّف Tickless النشاط المطابق تلقائيًا.",
        "Delete “{1}”?": "حذف «{1}»؟",
        "Delete project": "حذف المشروع",
        "Its sub-projects and rules are deleted too. Activity filed under it goes back to your other rules, and its time entries become unassigned.":
            "ستُحذف مشاريعه الفرعية وقواعده أيضًا. يعود النشاط المصنّف ضمنه إلى قواعدك الأخرى، وتصبح إدخالات وقته غير مصنّفة.",
        "Name": "الاسم",
        "Inside": "داخل",
        "Top level": "المستوى الأعلى",
        "Colour": "اللون",
        "Blue": "أزرق",
        "Orange": "برتقالي",
        "Aqua": "فيروزي",
        "Yellow": "أصفر",
        "Magenta": "وردي",
        "Green": "أخضر",
        "Violet": "بنفسجي",
        "Red": "أحمر",
        "Very distracting": "مشتّت جدًا",
        "Distracting": "مشتّت",
        "Neutral": "محايد",
        "Productive": "منتج",
        "Very productive": "منتج جدًا",
        "Hourly rate": "أجر الساعة",
        "Uses the parent project's rate of {1}.": "يستخدم أجر المشروع الأعلى: {1}.",
        "No rate: time entries here show hours but no amount.": "بدون أجر: تُظهر إدخالات الوقت هنا الساعات دون مبلغ.",
        "Rules": "القواعد",
        "No rules yet. Without one, activity lands here only when you file it by hand.":
            "لا قواعد بعد. بدونها لا يصل النشاط إلى هنا إلا إذا صنّفته يدويًا.",
        "contains": "يحتوي على",
        "contains…": "يحتوي على…",
        "Contains": "يحتوي على",
        "Field": "الحقل",
        "Add rule": "إضافة قاعدة",
        "New rule": "قاعدة جديدة",
        "Delete this rule": "حذف هذه القاعدة",
        "When##rule": "عندما",
        "Activity matching any rule is filed here automatically, past and future. Matching ignores capitals and accents. When rules from several projects match, the oldest rule wins; anything you file by hand always stays put.":
            "يُصنَّف هنا تلقائيًا كل نشاط يطابق أي قاعدة، سابقًا ولاحقًا. لا تتأثر المطابقة بحالة الأحرف أو التشكيل. إذا تطابقت قواعد من عدة مشاريع فالأقدم هي التي تُطبَّق، وما تصنّفه يدويًا يبقى في مكانه دائمًا.",
        "Matching ignores capitals and accents. The rule also re-files past activity you have not filed by hand.":
            "لا تتأثر المطابقة بحالة الأحرف أو التشكيل. كما تعيد القاعدة تصنيف النشاط السابق الذي لم تصنّفه يدويًا.",

        // MARK: Ask
        "Where did my week go?": "أين ذهب أسبوعي؟",
        "What was I doing at 11:00?": "ماذا كنت أفعل الساعة 11:00؟",
        "Draft my standup for today": "اكتب موجز يومي للفريق",
        "What is still unassigned this week?": "ما الذي لم يُصنَّف هذا الأسبوع؟",
        "New question": "سؤال جديد",
        "{1} · with your key": "{1} · بمفتاحك",
        "Ask about your time": "اسأل عن وقتك",
        "Ask about your time…": "اسأل عن وقتك…",
        "Open Integrations": "فتح التكاملات",
        "Ask Tickless needs Claude, OpenAI or Gemini with your own key. The model on this Mac writes summaries only.":
            "يحتاج «اسأل Tickless» إلى Claude أو OpenAI أو Gemini بمفتاحك الخاص. النموذج الموجود على هذا الـ Mac يكتب الملخّصات فقط.",
        "Add an API key for Claude, OpenAI or Gemini in Integrations, then switch on Ask Tickless.":
            "أضف مفتاح API لـ Claude أو OpenAI أو Gemini في التكاملات، ثم فعّل «اسأل Tickless».",
        "Switch on Ask Tickless in Integrations to ask questions such as “where did my week go?”":
            "فعّل «اسأل Tickless» في التكاملات لطرح أسئلة مثل «أين ذهب أسبوعي؟»",
        "Ask anything about your tracked time. Tickless looks the answer up on this Mac and sends {1} only what answers the question.":
            "اسأل أي شيء عن وقتك المسجّل. يبحث Tickless عن الإجابة على هذا الـ Mac ولا يرسل إلى {1} إلا ما يجيب عن السؤال.",
        "Looking it up…": "يجري البحث…",
        "Looked up on this Mac": "تم البحث على هذا الـ Mac",
        "Looked up on this Mac · {1}": "تم البحث على هذا الـ Mac · {1}",
        "Change in Integrations": "تغيير في التكاملات",
        "Sent to {1} with your key: your question and what the tools returned, without window titles, addresses or paths.":
            "يُرسل إلى {1} بمفتاحك: سؤالك وما أعادته الأدوات، دون عناوين النوافذ أو الصفحات أو المسارات.",
        "Sent to {1} with your key: your question and what the tools returned, including window titles and addresses.":
            "يُرسل إلى {1} بمفتاحك: سؤالك وما أعادته الأدوات، بما في ذلك عناوين النوافذ والصفحات.",
        "Proposed change · New time entry": "تغيير مقترح · إدخال وقت جديد",
        "Proposed change · File activity": "تغيير مقترح · تصنيف نشاط",
        "When": "الوقت",
        "Discard": "تجاهل الاقتراح",
        "Added to your time entries": "أُضيف إلى إدخالات الوقت",
        "Filed": "تم التصنيف",
        "Discarded. Nothing changed.": "تم تجاهل الاقتراح. لم يتغيّر شيء.",
        "Ask Tickless needs Claude, OpenAI or Gemini with a saved key. Set it up in Integrations.":
            "يحتاج «اسأل Tickless» إلى Claude أو OpenAI أو Gemini بمفتاح محفوظ. يمكنك إعداده في التكاملات.",
        "This took more lookups than Ask Tickless allows for one question. Try asking something narrower.":
            "احتاج هذا السؤال إلى عمليات بحث أكثر من المسموح به لسؤال واحد. جرّب سؤالًا أكثر تحديدًا.",
        "until {1}": "حتى {1}",
        "by {1}": "حسب {1}",
        "{1} as a time entry": "{1} كإدخال وقت",
        "{1} and others": "{1} وغيرها",
        "on {1}": "يوم {1}",
        "from {1} to {2}": "من {1} إلى {2}",
        "Mark {1} as unassigned": "جعل {1} غير مصنّف",
        "File {1} under {2}": "تصنيف {1} ضمن {2}",
        "{1} in {2}. Rules will no longer move them.": "{1} في {2}. لن تنقلها القواعد بعد الآن.",
        "Time summary": "ملخّص الوقت",
        "List activities": "عرض الأنشطة",
        "Search activities": "البحث في الأنشطة",
        "What was I doing": "ماذا كنت أفعل",
        "List projects": "عرض المشاريع",
        "List time entries": "عرض إدخالات الوقت",
        "Create a time entry": "إنشاء إدخال وقت",
        "File activity under a project": "تصنيف نشاط ضمن مشروع",

        // MARK: Integrations
        "All off · everything stays on this Mac": "الكل معطّل · يبقى كل شيء على هذا الـ Mac",
        "{1} of 3 on": "{1} من 3 مفعّلة",
        "AI provider: {1}": "مزوّد الذكاء الاصطناعي: {1}",
        "AI provider": "مزوّد الذكاء الاصطناعي",
        "One key for AI summaries and Ask Tickless. Added once, used by both.":
            "مفتاح واحد لملخّصات الذكاء الاصطناعي و«اسأل Tickless». يُضاف مرة واحدة ويستخدمه الاثنان.",
        "Built into macOS. Summaries only.": "مدمج في macOS. للملخّصات فقط.",
        "Key saved": "المفتاح محفوظ",
        "With your own key": "بمفتاحك الخاص",
        "Not chosen": "لم يُحدَّد",
        "Needs a key": "يحتاج إلى مفتاح",
        "Key not accepted": "المفتاح غير مقبول",
        "Connected": "متصل",
        "Model": "النموذج",
        "{1} API key": "مفتاح API لـ {1}",
        "Checking…": "يجري التحقق…",
        "Saved, but not accepted": "محفوظ لكنه غير مقبول",
        "Saved in your keychain": "محفوظ في سلسلة المفاتيح",
        "Check again": "تحقّق مجددًا",
        "Key": "المفتاح",
        "Checked {1}. {2} accepted the key.": "تم التحقق {1}. قبِل {2} المفتاح.",
        "Save checks the key with one small request to {1}, which sends none of your data. A key that is not accepted is not kept.":
            "يتحقق «حفظ» من المفتاح بطلب صغير واحد إلى {1} لا يتضمّن أيًا من بياناتك. لا يُحتفظ بالمفتاح إذا لم يُقبل.",
        "today at {1}": "اليوم الساعة {1}",
        "Paste your key": "الصق مفتاحك",
        "Summaries are written by the model built into macOS. Nothing leaves this Mac. Ask Tickless needs Claude, OpenAI or Gemini.":
            "يكتب الملخّصات النموذج المدمج في macOS. لا يغادر أي شيء هذا الـ Mac. يحتاج «اسأل Tickless» إلى Claude أو OpenAI أو Gemini.",
        "Your key is stored in the macOS keychain and read only when a request is made. Nothing is sent until you press Write summary or ask a question.":
            "يُحفظ مفتاحك في سلسلة مفاتيح macOS ولا يُقرأ إلا عند إرسال طلب. لا يُرسل شيء حتى تضغط «كتابة ملخّص» أو تطرح سؤالًا.",
        "If Claude declines a request, the API may answer with a fallback model.":
            "إذا رفض Claude طلبًا، فقد تجيب الواجهة البرمجية بنموذج بديل.",
        "Tickless asks OpenAI not to store the responses.": "يطلب Tickless من OpenAI عدم تخزين الردود.",
        "Use it for": "الاستخدام",
        "AI summaries": "ملخّصات الذكاء الاصطناعي",
        "A short written account of a day or a week. On Reports, as Recap this day on the Timeline, and as Draft notes on time entries.":
            "ملخّص مكتوب قصير ليوم أو أسبوع: في التقارير، وفي «كتابة موجز لليوم» على المخطط الزمني، وفي «صياغة ملاحظات» لإدخالات الوقت.",
        "Ask Tickless": "اسأل Tickless",
        "Ask questions about your time on the Ask screen. Tickless looks the answer up on this Mac and sends {1} only what answers the question.":
            "اطرح أسئلة عن وقتك في شاشة «اسأل». يبحث Tickless عن الإجابة على هذا الـ Mac ولا يرسل إلى {1} إلا ما يجيب عن السؤال.",
        "Ask questions about your time on the Ask screen. Needs Claude, OpenAI or Gemini with your own key.":
            "اطرح أسئلة عن وقتك في شاشة «اسأل». يحتاج إلى Claude أو OpenAI أو Gemini بمفتاحك الخاص.",
        "Let Ask Tickless add entries and file activity": "السماح لـ «اسأل Tickless» بإضافة إدخالات وتصنيف النشاط",
        "Each change comes back as a card. Nothing is written until you press Add.":
            "يظهر كل تغيير كبطاقة. لا يُكتب شيء حتى تضغط «إضافة».",
        "Hide window titles, addresses and file paths": "إخفاء عناوين النوافذ والصفحات ومسارات الملفات",
        "{1} still sees apps, projects and durations.": "يظل {1} يرى التطبيقات والمشاريع والمُدد.",
        "The provider still sees apps, projects and durations.": "يظل المزوّد يرى التطبيقات والمشاريع والمُدد.",
        "Open Ask": "فتح «اسأل»",
        "Outside assistants": "المساعدون الخارجيون",
        "Claude Code, Claude Desktop, Codex or the Gemini CLI, through the MCP server. Needs no key here.":
            "Claude Code أو Claude Desktop أو Codex أو Gemini CLI عبر خادم MCP. لا يحتاج إلى مفتاح هنا.",
        "Let AI assistants read my time": "السماح لمساعدي الذكاء الاصطناعي بقراءة وقتي",
        "Hide setup": "إخفاء الإعداد",
        "Show setup": "إظهار الإعداد",
        "Let assistants add entries and file activity": "السماح للمساعدين بإضافة إدخالات وتصنيف النشاط",
        "Off means read only.": "التعطيل يعني القراءة فقط.",
        "Assistants still see apps, projects and durations.": "يظل المساعدون يرون التطبيقات والمشاريع والمُدد.",
        "Tickless includes an MCP server, a small program an assistant starts on this Mac. It opens no network connection itself, and it answers nothing until the switch at the top is on. What an assistant reads is sent to that assistant’s provider.":
            "يتضمّن Tickless خادم MCP، وهو برنامج صغير يشغّله المساعد على هذا الـ Mac. لا يفتح بنفسه أي اتصال بالشبكة، ولا يجيب عن شيء حتى يُفعَّل المفتاح في الأعلى. ما يقرؤه المساعد يُرسل إلى مزوّد ذلك المساعد.",
        "Connect": "الاتصال",
        "Assistant": "المساعد",
        "What an assistant can do": "ما يمكن للمساعد فعله",
        "Run this once in Terminal. Then ask Claude something like “what did I work on this week?”":
            "نفّذ هذا مرة واحدة في Terminal. ثم اسأل Claude مثلًا: «على ماذا عملت هذا الأسبوع؟»",
        "Add this to claude_desktop_config.json, then restart Claude Desktop.":
            "أضف هذا إلى الملف claude_desktop_config.json، ثم أعد تشغيل Claude Desktop.",
        "Run this once in Terminal. OpenAI’s Codex in the terminal and in your editor share this setup.":
            "نفّذ هذا مرة واحدة في Terminal. يتشارك Codex من OpenAI هذا الإعداد في Terminal وفي محرّرك.",
        "Run this once in Terminal. It adds Tickless to ~/.gemini/settings.json for every folder.":
            "نفّذ هذا مرة واحدة في Terminal. يضيف Tickless إلى الملف ~/.gemini/settings.json لكل المجلدات.",
        "What leaves this Mac": "ما يغادر هذا الـ Mac",
        "What a connected assistant asks for, without titles, addresses or paths":
            "ما يطلبه المساعد المتصل، دون عناوين أو مسارات",
        "What a connected assistant asks for": "ما يطلبه المساعد المتصل",
        "A table of the period to {1}, when you press Write summary": "جدول الفترة إلى {1} عند الضغط على «كتابة ملخّص»",
        "Your question and the tool results that answer it, without titles, addresses or paths, to {1}":
            "سؤالك ونتائج الأدوات التي تجيب عنه، دون عناوين أو مسارات، إلى {1}",
        "Your question and the tool results that answer it, to {1}": "سؤالك ونتائج الأدوات التي تجيب عنه، إلى {1}",

        // MARK: Privacy and settings
        "Nothing leaves this Mac unless you ask": "لا يغادر شيء هذا الـ Mac إلا بطلبك",
        "Everything stays on this Mac": "يبقى كل شيء على هذا الـ Mac",
        "Tracking": "التتبّع",
        "Track automatically": "التتبّع تلقائيًا",
        "Open at login": "الفتح عند تسجيل الدخول",
        "macOS is waiting for you to allow Tickless under Login Items.":
            "ينتظر macOS أن تسمح لـ Tickless ضمن «عناصر تسجيل الدخول».",
        "Open Login Items…": "فتح عناصر تسجيل الدخول…",
        "Stop counting after {1} without keyboard or mouse": "إيقاف العدّ عند عدم استخدام لوحة المفاتيح أو الماوس لمدة: {1}",
        "Keep counting while a video or call holds the display awake":
            "مواصلة العدّ أثناء فيديو أو مكالمة تُبقي الشاشة مضاءة",
        "When you come back from a break, the idle time is removed back to your last input. Use the Timeline to add what you did away from the Mac.":
            "عند عودتك من استراحة، يُحذف وقت الخمول حتى آخر استخدام لك. استخدم المخطط الزمني لإضافة ما فعلته بعيدًا عن الـ Mac.",
        "Permissions": "الأذونات",
        "Window titles and documents": "عناوين النوافذ والمستندات",
        "Reading": "تجري القراءة",
        "Not allowed": "غير مسموح",
        "{1} tabs": "علامات تبويب {1}",
        "Accessibility lets Tickless read window titles, the tab in front and open documents, and notice the moment you switch between them. Safari and Chrome-family browsers also hand over the page address themselves; macOS asks once per browser. Other browsers are read through Accessibility. Private and incognito windows are never recorded.":
            "تتيح تسهيلات الاستخدام لـ Tickless قراءة عناوين النوافذ وعلامة التبويب المفتوحة والمستندات، وملاحظة لحظة التنقّل بينها. كما يقدّم Safari والمتصفحات من عائلة Chrome عنوان الصفحة مباشرة؛ يسألك macOS مرة واحدة لكل متصفّح. تُقرأ المتصفحات الأخرى عبر تسهيلات الاستخدام. لا تُسجَّل النوافذ الخاصة أبدًا.",
        "Reading addresses": "تجري قراءة العناوين",
        "Titles only": "أسماء الصفحات فقط",
        "Never track": "عدم التتبّع أبدًا",
        "Nothing excluded.": "لا شيء مستثنى.",
        "Track this again": "تتبّع هذا مجددًا",
        "Kind": "النوع",
        "Value": "القيمة",
        "App name, e.g. 1Password": "اسم التطبيق، مثل 1Password",
        "Website, e.g. mybank.com": "الموقع، مثل mybank.com",
        "Word in a title or address": "كلمة في عنوان النافذة أو الصفحة",
        "Matching apps, websites (including subdomains) and window titles or addresses containing a keyword are never written to disk. Private windows in Chrome-family browsers and Firefox are skipped automatically. Safari does not tell other apps whether a window is private, so list sensitive sites here or pause tracking.":
            "لا يُكتب على القرص أبدًا ما يطابق من التطبيقات والمواقع (بما فيها النطاقات الفرعية) وعناوين النوافذ والصفحات التي تحتوي على كلمة مفتاحية. تُتخطّى تلقائيًا النوافذ الخاصة في Firefox والمتصفحات من عائلة Chrome. لا يخبر Safari التطبيقات الأخرى بأن النافذة خاصة، لذا أضف المواقع الحساسة هنا أو أوقف التتبّع مؤقتًا.",
        "AI features": "ميزات الذكاء الاصطناعي",
        "All are off until you switch them on. Their switches, and what each one sends off this Mac, are on the Integrations screen.":
            "كلها معطّلة حتى تفعّلها. تجد مفاتيحها، وما يرسله كل منها خارج هذا الـ Mac، في شاشة التكاملات.",
        "Feedback": "الملاحظات",
        "Tickless sends nothing by itself. Feedback opens as a GitHub issue in your browser, with what you wrote and, if you choose, a few counts about how the app is set up. You read all of it before it goes.":
            "لا يرسل Tickless شيئًا من تلقاء نفسه. تُفتح الملاحظات كبلاغ على GitHub في متصفّحك، وفيها ما كتبته، وإن أردت بعض الأرقام عن إعداد التطبيق. تقرأ كل ذلك قبل إرساله.",
        "Your data": "بياناتك",
        "Stored at": "مكان التخزين",
        "Erase recorded activity…": "مسح النشاط المسجّل…",
        "Everything stays in this one file on your Mac. The only network requests Tickless makes are the summaries and questions you send {1}.":
            "يبقى كل شيء في هذا الملف الواحد على الـ Mac. طلبات الشبكة الوحيدة التي يجريها Tickless هي الملخّصات والأسئلة التي ترسلها إلى {1}.",
        "Everything stays in this one file on your Mac. Tickless makes no network connections.":
            "يبقى كل شيء في هذا الملف الواحد على الـ Mac. لا يجري Tickless أي اتصال بالشبكة.",
        "Erase all recorded activity, time entries and focus rounds?":
            "هل تريد مسح كل النشاط المسجّل وإدخالات الوقت وجولات التركيز؟",
        "Erase everything recorded": "مسح كل ما سُجّل",
        "Projects, rules and settings are kept. This cannot be undone.":
            "تبقى المشاريع والقواعد والإعدادات. لا يمكن التراجع عن ذلك.",

        // MARK: Feedback
        "What happened, and what did you expect instead?": "ماذا حدث، وماذا كنت تتوقع بدلًا من ذلك؟",
        "What would make Tickless more useful to you?": "ما الذي يجعل Tickless أكثر فائدة لك؟",
        "What is on your mind?": "ما الذي يدور في ذهنك؟",
        "Send feedback": "إرسال ملاحظات",
        "Say what to fix or what to build next. You see everything before it leaves this Mac.":
            "أخبرنا بما يجب إصلاحه أو بناؤه لاحقًا. ترى كل شيء قبل أن يغادر هذا الـ Mac.",
        "About": "الموضوع",
        "Tickless quit unexpectedly on {1}.": "أُغلق Tickless بشكل غير متوقع في {1}.",
        "Its crash report can show the cause. Drag the file into the issue to attach it. Read it first: it names folders on your Mac.":
            "قد يوضح تقرير التعطّل السبب. اسحب الملف إلى البلاغ لإرفاقه. اقرأه أولًا: فهو يذكر أسماء مجلدات على الـ Mac.",
        "Include these details": "تضمين هذه التفاصيل",
        "Counts and settings only. No window titles, addresses, app names, file paths, project names or rules.":
            "أرقام وإعدادات فقط. دون عناوين نوافذ أو صفحات أو أسماء تطبيقات أو مسارات ملفات أو أسماء مشاريع أو قواعد.",
        "Open on GitHub starts a new public issue in your browser with this filled in. Nothing is sent until you submit it there. No GitHub account? Copy the text and send it any way you like.":
            "يبدأ «فتح على GitHub» بلاغًا عامًا جديدًا في متصفّحك مع تعبئة هذا النص. لا يُرسل شيء حتى ترسله من هناك. ليس لديك حساب GitHub؟ انسخ النص وأرسله بالطريقة التي تفضّلها.",
        "The message was too long for a link, so the full text is on the clipboard. Paste it into the issue.":
            "الرسالة أطول من أن يتسع لها الرابط، لذا نُسخ النص الكامل إلى الحافظة. الصقه في البلاغ.",
        "Copy text": "نسخ النص",
        "Open on GitHub": "فتح على GitHub",

        // MARK: Things that went wrong
        "Tickless could not open its database, so nothing will be saved this session.":
            "تعذّر على Tickless فتح قاعدة بياناته، لذا لن يُحفظ شيء في هذه الجلسة.",
        "macOS did not let Tickless save the key to your keychain.":
            "لم يسمح macOS لـ Tickless بحفظ المفتاح في سلسلة المفاتيح.",
        "There is not enough tracked time in this period to summarize.": "لا يوجد وقت مسجّل كافٍ في هذه الفترة لتلخيصه.",
        "No activity was recorded during this entry, so there is nothing to draft from.":
            "لم يُسجَّل أي نشاط خلال هذا الإدخال، فلا يوجد ما تُصاغ منه الملاحظات.",
        "Open at login can only be changed in a normal run of Tickless.app.":
            "لا يمكن تغيير الفتح عند تسجيل الدخول إلا عند تشغيل Tickless.app بشكل عادي.",
        "macOS did not accept the change to open at login.": "لم يقبل macOS تغيير الفتح عند تسجيل الدخول.",
        "This Mac does not support Apple Intelligence.": "هذا الـ Mac لا يدعم Apple Intelligence.",
        "Turn on Apple Intelligence in System Settings to use this.": "فعّل Apple Intelligence في إعدادات النظام لاستخدام هذا.",
        "macOS is still downloading the model. Try again later.": "لا يزال macOS ينزّل النموذج. حاول لاحقًا.",
        "The model built into macOS is not available right now.": "النموذج المدمج في macOS غير متاح حاليًا.",
        "This needs macOS 26 or later with Apple Intelligence.": "يتطلّب هذا macOS 26 أو أحدث مع Apple Intelligence.",
        "No AI provider is chosen. Choose one in Integrations.": "لم يُحدَّد مزوّد ذكاء اصطناعي. اختر واحدًا في التكاملات.",
        "The model sent back an empty summary. Please try again.": "أعاد النموذج ملخّصًا فارغًا. حاول مرة أخرى.",
        "This period is too long for the model on this Mac. Choose a shorter one.":
            "هذه الفترة أطول مما يستوعبه النموذج الموجود على هذا الـ Mac. اختر فترة أقصر.",
        "The model on this Mac declined to summarize this period.": "رفض النموذج الموجود على هذا الـ Mac تلخيص هذه الفترة.",
        "The model on this Mac does not support the language of this activity.":
            "النموذج الموجود على هذا الـ Mac لا يدعم لغة هذا النشاط.",
        "The model on this Mac could not write a summary.": "تعذّر على النموذج الموجود على هذا الـ Mac كتابة ملخّص.",
        "Add your {1} API key in Integrations first.": "أضف مفتاح API لـ {1} في التكاملات أولًا.",
        "{1} does not know that model. Pick another one in Integrations.": "لا يعرف {1} هذا النموذج. اختر غيره في التكاملات.",
        "This Mac is offline, so {1} could not be reached.": "هذا الـ Mac غير متصل بالإنترنت، لذا تعذّر الوصول إلى {1}.",
        "{1} took too long to answer. Please try again.": "استغرق {1} وقتًا طويلًا للرد. حاول مرة أخرى.",
        "{1} could not be reached.": "تعذّر الوصول إلى {1}.",
        "{1} did not accept the API key. Check it in Integrations.": "لم يقبل {1} مفتاح API. راجعه في التكاملات.",
        "{1} did not accept the API key. Check that you copied all of it, and that it is still active.":
            "لم يقبل {1} مفتاح API. تأكد من أنك نسخته كاملًا وأنه لا يزال فعّالًا.",
        "This API key is not allowed to use that model.": "لا يُسمح لمفتاح API هذا باستخدام ذلك النموذج.",
        "This period is too long to summarize in one go. Choose a shorter one.":
            "هذه الفترة أطول من أن تُلخَّص دفعة واحدة. اختر فترة أقصر.",
        "Too many requests, or the account is out of credit. Wait a minute and try again.":
            "الطلبات كثيرة جدًا، أو نفد رصيد الحساب. انتظر دقيقة ثم حاول مجددًا.",
        "{1} is busy or unavailable right now. Please try again in a minute.": "{1} مشغول أو غير متاح الآن. حاول بعد دقيقة.",
        "{1} returned an error ({2}).": "أعاد {1} خطأ ({2}).",
        "{1} sent a reply that could not be read. Please try again.": "أرسل {1} ردًا تعذّرت قراءته. حاول مرة أخرى.",
        "{1} declined to summarize this period. Try a different period or model.":
            "رفض {1} تلخيص هذه الفترة. جرّب فترة أخرى أو نموذجًا آخر.",
        "The summary was cut off before it finished. Please try again.": "انقطع الملخّص قبل أن يكتمل. حاول مرة أخرى.",
        "{1} sent back an empty summary. Please try again.": "أعاد {1} ملخّصًا فارغًا. حاول مرة أخرى.",
    ]
}
