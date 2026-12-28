import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

// Flutter supplies Arabic controls but no Badini bundle. Use Badini copy for
// standard menus and text selection as well as the app's own translations.
List<LocalizationsDelegate<dynamic>> zosLocalizations(bool badini) => [
  if (badini) const _BadiniMaterialDelegate(),
  if (badini) const _BadiniCupertinoDelegate(),
  ...GlobalMaterialLocalizations.delegates,
];

class _BadiniMaterialDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _BadiniMaterialDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';
  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const BadiniMaterialLocalizations());
  @override
  bool shouldReload(_BadiniMaterialDelegate old) => false;
}

class _BadiniCupertinoDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _BadiniCupertinoDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';
  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture(const BadiniCupertinoLocalizations());
  @override
  bool shouldReload(_BadiniCupertinoDelegate old) => false;
}

const _months = [
  'کانوونا دووێ',
  'شوبات',
  'ئادار',
  'نیسان',
  'گولان',
  'حوزەیران',
  'تەمووز',
  'تەباخ',
  'ئەیلوول',
  'چریا ئێکێ',
  'چریا دووێ',
  'کانوونا ئێکێ',
];
const _weekdays = [
  'ئێکشەمب',
  'دووشەمب',
  'سێشەمب',
  'چارشەمب',
  'پێنجشەمب',
  'ئەینی',
  'شەمبی',
];

class BadiniMaterialLocalizations extends DefaultMaterialLocalizations {
  const BadiniMaterialLocalizations();
  @override
  String get openAppDrawerTooltip => "مێنویا گەڕانێ ڤەکە";
  @override
  String get backButtonTooltip => "ڤەگەڕە";
  @override
  String get clearButtonTooltip => "نڤیسینێ پاک بکە";
  @override
  String get closeButtonTooltip => "دابخە";
  @override
  String get deleteButtonTooltip => "ژێ ببە";
  @override
  String get moreButtonTooltip => "پتر";
  @override
  String get nextMonthTooltip => "هەیڤا بهێت";
  @override
  String get previousMonthTooltip => "هەیڤا بۆری";
  @override
  String get nextPageTooltip => "پەڕا بهێت";
  @override
  String get previousPageTooltip => "پەڕا بۆری";
  @override
  String get firstPageTooltip => "پەڕا ئێکێ";
  @override
  String get lastPageTooltip => "پەڕا دوماهیێ";
  @override
  String get showMenuTooltip => "مێنویێ نیشان بدە";
  @override
  String get drawerLabel => "مێنویا گەڕانێ";
  @override
  String get menuBarMenuLabel => "مێنو";
  @override
  String get popupMenuLabel => "مێنویا ڤەبووی";
  @override
  String get dialogLabel => "پەنجەرەیا ئاخفتنێ";
  @override
  String get alertDialogLabel => "ئاگەهداری";
  @override
  String get searchFieldLabel => "لێگەڕین";
  @override
  String get currentDateLabel => "ئەڤڕۆ";
  @override
  String get selectedDateLabel => "هەلبژارتی";
  @override
  String get scrimLabel => "پاشبنەما";
  @override
  String get bottomSheetLabel => "پانێلا خوارێ";
  @override
  String get licensesPageTitle => "مۆڵەت";
  @override
  String get rowsPerPageTitle => "ڕێز د هەر پەڕەکێ دا:";
  @override
  String get cancelButtonLabel => "بەتال بکە";
  @override
  String get closeButtonLabel => "دابخە";
  @override
  String get continueButtonLabel => "بەردەوام بە";
  @override
  String get copyButtonLabel => "کۆپی بکە";
  @override
  String get cutButtonLabel => "ژێکە";
  @override
  String get scanTextButtonLabel => "نڤیسینێ سکان بکە";
  @override
  String get okButtonLabel => "باشە";
  @override
  String get pasteButtonLabel => "پێڤە بکە";
  @override
  String get selectAllButtonLabel => "هەمییان هەلبژێرە";
  @override
  String get lookUpButtonLabel => "ل واتایێ بگەڕە";
  @override
  String get searchWebButtonLabel => "ل وێبێ بگەڕە";
  @override
  String get shareButtonLabel => "پارڤە بکە";
  @override
  String get viewLicensesButtonLabel => "مۆڵەتان ببینە";
  @override
  String get anteMeridiemAbbreviation => "بەری نیڤڕۆ";
  @override
  String get postMeridiemAbbreviation => "پشتی نیڤڕۆ";
  @override
  String get timePickerHourModeAnnouncement => "دەمژمێران هەلبژێرە";
  @override
  String get timePickerMinuteModeAnnouncement => "خولەکان هەلبژێرە";
  @override
  String get modalBarrierDismissLabel => "دابخە";
  @override
  String get menuDismissLabel => "مێنویێ دابخە";
  @override
  String get signedInLabel => "چوویە ژوور";
  @override
  String get hideAccountsLabel => "ئەکاونتان ڤەشێرە";
  @override
  String get showAccountsLabel => "ئەکاونتان نیشان بدە";
  @override
  String get reorderItemUp => "ببە سەرێ";
  @override
  String get reorderItemDown => "ببە خوارێ";
  @override
  String get reorderItemLeft => "ببە چەپێ";
  @override
  String get reorderItemRight => "ببە ڕاستێ";
  @override
  String get reorderItemToEnd => "ببە دوماهیێ";
  @override
  String get reorderItemToStart => "ببە دەستپێکێ";
  @override
  String get expandedIconTapHint => "کۆم بکە";
  @override
  String get collapsedIconTapHint => "ڤەکە";
  @override
  String get expansionTileExpandedHint => "بۆ کۆمکرنێ دوو جاران لێ بدە";
  @override
  String get expansionTileCollapsedHint => "بۆ ڤەکرنێ دوو جاران لێ بدە";
  @override
  String get expansionTileExpandedTapHint => "کۆم بکە";
  @override
  String get expansionTileCollapsedTapHint => "بۆ هووردەکاریێن پتر ڤەکە";
  @override
  String get expandedHint => "کۆمکری";
  @override
  String get collapsedHint => "ڤەکری";
  @override
  String get refreshIndicatorSemanticLabel => "نوو بکەڤە";
  @override
  String get selectYearSemanticsLabel => "سالێ هەلبژێرە";
  @override
  String get unspecifiedDate => "بەروار";
  @override
  String get unspecifiedDateRange => "ماوەیا بەرواران";
  @override
  String get dateInputLabel => "بەرواری بنڤیسە";
  @override
  String get dateRangeStartLabel => "بەروارێ دەستپێکێ";
  @override
  String get dateRangeEndLabel => "بەروارێ دوماهیێ";
  @override
  String get invalidDateFormatLabel => "شێوەیێ بەرواری خەلەتە.";
  @override
  String get invalidDateRangeLabel => "ماوەیا بەرواران خەلەتە.";
  @override
  String get dateOutOfRangeLabel => "بەروار ل دەرڤەی ماوەیێیە.";
  @override
  String get saveButtonLabel => "پاشەکەفت بکە";
  @override
  String get datePickerHelpText => "بەرواری هەلبژێرە";
  @override
  String get dateRangePickerHelpText => "ماوەیێ هەلبژێرە";
  @override
  String get calendarModeButtonLabel => "بگوهۆڕە بۆ ڕۆژژمێریێ";
  @override
  String get inputDateModeButtonLabel => "بگوهۆڕە بۆ نڤیسینێ";
  @override
  String get timePickerDialHelpText => "دەمی هەلبژێرە";
  @override
  String get timePickerInputHelpText => "دەمی بنڤیسە";
  @override
  String get timePickerHourLabel => "دەمژمێر";
  @override
  String get timePickerMinuteLabel => "خولەک";
  @override
  String get invalidTimeLabel => "دەمەکێ دروست بنڤیسە";
  @override
  String get dialModeButtonLabel => "بگوهۆڕە بۆ هەلبژێرا دەمژمێریێ";
  @override
  String get inputTimeModeButtonLabel => "بگوهۆڕە بۆ نڤیسینا دەمی";
  @override
  String get keyboardKeyChannelDown => "کەناڵا بهێت";
  @override
  String get keyboardKeyChannelUp => "کەناڵا بۆری";
  @override
  String get keyboardKeyPower => "ڤەکرن";
  @override
  String get keyboardKeyPowerOff => "ڤەمراندن";
  @override
  String get keyboardKeySelect => "هەلبژێرە";
  @override
  String get keyboardKeySpace => "بۆشایی";
  @override
  String get keyboardKeyNumpad0 => "ژمارە 0";
  @override
  String get keyboardKeyNumpad1 => "ژمارە 1";
  @override
  String get keyboardKeyNumpad2 => "ژمارە 2";
  @override
  String get keyboardKeyNumpad3 => "ژمارە 3";
  @override
  String get keyboardKeyNumpad4 => "ژمارە 4";
  @override
  String get keyboardKeyNumpad5 => "ژمارە 5";
  @override
  String get keyboardKeyNumpad6 => "ژمارە 6";
  @override
  String get keyboardKeyNumpad7 => "ژمارە 7";
  @override
  String get keyboardKeyNumpad8 => "ژمارە 8";
  @override
  String get keyboardKeyNumpad9 => "ژمارە 9";
  @override
  String get keyboardKeyNumpadAdd => "دوگما ژمارەیان +";
  @override
  String get keyboardKeyNumpadComma => "دوگما ژمارەیان ,";
  @override
  String get keyboardKeyNumpadDecimal => "دوگما ژمارەیان .";
  @override
  String get keyboardKeyNumpadDivide => "دوگما ژمارەیان /";
  @override
  String get keyboardKeyNumpadEnter => "دوگما ژمارەیان Enter";
  @override
  String get keyboardKeyNumpadEqual => "دوگما ژمارەیان =";
  @override
  String get keyboardKeyNumpadMultiply => "دوگما ژمارەیان *";
  @override
  String get keyboardKeyNumpadParenLeft => "دوگما ژمارەیان (";
  @override
  String get keyboardKeyNumpadParenRight => "دوگما ژمارەیان )";
  @override
  String get keyboardKeyNumpadSubtract => "دوگما ژمارەیان -";
  @override
  String formatShortDate(DateTime date) =>
      '${date.day} ${_months[date.month - 1]} ${date.year}';
  @override
  String formatMediumDate(DateTime date) =>
      '${_weekdays[date.weekday % 7]}، ${date.day} ${_months[date.month - 1]}';
  @override
  String formatFullDate(DateTime date) =>
      '${formatMediumDate(date)} ${date.year}';
  @override
  String formatMonthYear(DateTime date) =>
      '${_months[date.month - 1]} ${date.year}';
  @override
  String formatShortMonthDay(DateTime date) =>
      '${date.day} ${_months[date.month - 1]}';
  @override
  List<String> get narrowWeekdays => const ['ئ', 'د', 'س', 'چ', 'پ', 'ئ', 'ش'];
  @override
  String dateRangeStartDateSemanticLabel(String formattedDate) =>
      'بەروارێ دەستپێکێ $formattedDate';
  @override
  String dateRangeEndDateSemanticLabel(String formattedDate) =>
      'بەروارێ دوماهیێ $formattedDate';
  @override
  String scrimOnTapHint(String modalRouteContentName) =>
      '$modalRouteContentName دابخە';
  @override
  String aboutListTileTitle(String applicationName) =>
      'دەربارەی $applicationName';
  @override
  String licensesPackageDetailText(int licenseCount) => '$licenseCount مۆڵەت';
  @override
  String pageRowsInfoTitle(
    int firstRow,
    int lastRow,
    int rowCount,
    bool rowCountIsApproximate,
  ) =>
      '$firstRow–$lastRow ژ ${rowCountIsApproximate ? 'نێزیکی ' : ''}$rowCount';
  @override
  String tabLabel({required int tabIndex, required int tabCount}) =>
      'خشتە $tabIndex ژ $tabCount';
  @override
  String selectedRowCountTitle(int selectedRowCount) =>
      '$selectedRowCount ڕێز هاتینە هەلبژارتن';
  @override
  String remainingTextFieldCharacterCount(int remaining) =>
      '$remaining پیت ماینە';
}

class BadiniCupertinoLocalizations extends DefaultCupertinoLocalizations {
  const BadiniCupertinoLocalizations();
  @override
  String get cutButtonLabel => "ژێکە";
  @override
  String get copyButtonLabel => "کۆپی بکە";
  @override
  String get pasteButtonLabel => "پێڤە بکە";
  @override
  String get selectAllButtonLabel => "هەمییان هەلبژێرە";
  @override
  String get lookUpButtonLabel => "ل واتایێ بگەڕە";
  @override
  String get searchWebButtonLabel => "ل وێبێ بگەڕە";
  @override
  String get shareButtonLabel => "پارڤە بکە";
  @override
  String get modalBarrierDismissLabel => "دابخە";
  @override
  String get menuDismissLabel => "مێنویێ دابخە";
  @override
  String get cancelButtonLabel => "بەتال بکە";
  @override
  String get alertDialogLabel => "ئاگەهداری";
  @override
  String get anteMeridiemAbbreviation => "بەری نیڤڕۆ";
  @override
  String get postMeridiemAbbreviation => "پشتی نیڤڕۆ";
  @override
  String get expansionTileExpandedHint => "بۆ کۆمکرنێ دوو جاران لێ بدە";
  @override
  String get expansionTileCollapsedHint => "بۆ ڤەکرنێ دوو جاران لێ بدە";
  @override
  String get expansionTileExpandedTapHint => "کۆم بکە";
  @override
  String get expansionTileCollapsedTapHint => "بۆ هووردەکاریێن پتر ڤەکە";
  @override
  String get expandedHint => "کۆمکری";
  @override
  String get collapsedHint => "ڤەکری";
  @override
  String get clearButtonLabel => "پاک بکە";
  @override
  String get noSpellCheckReplacementsLabel => "چ جێگر نەهاتنە دیتن";
  @override
  String get searchTextFieldPlaceholderLabel => "لێگەڕین";
  @override
  String get backButtonLabel => "ڤەگەڕە";
  @override
  String get todayLabel => "ئەڤڕۆ";
  @override
  String datePickerMonth(int monthIndex) => _months[monthIndex - 1];
  @override
  String datePickerStandaloneMonth(int monthIndex) => _months[monthIndex - 1];
  @override
  String datePickerDayOfMonth(int dayIndex, [int? weekDay]) =>
      weekDay == null ? '$dayIndex' : '${_weekdays[weekDay % 7]} $dayIndex';
  @override
  String datePickerHourSemanticsLabel(int hour) => 'دەمژمێر $hour';
  @override
  String datePickerMinuteSemanticsLabel(int minute) => '$minute خولەک';
  @override
  String datePickerMediumDate(DateTime date) =>
      const BadiniMaterialLocalizations().formatMediumDate(date);
  @override
  String tabSemanticsLabel({required int tabIndex, required int tabCount}) =>
      'خشتە $tabIndex ژ $tabCount';
  @override
  String timerPickerHourLabel(int hour) => 'دەمژمێر';
  @override
  String timerPickerMinuteLabel(int minute) => 'خولەک';
  @override
  String timerPickerSecondLabel(int second) => 'چرکە';
}
