import 'package:material_ui/material_ui.dart';

/// Иконка категории по её slug/названию — перенос `src/lib/categoryIcons.ts`
/// на набор Material Icons (контурные иконки, как lucide в веб-версии).
IconData categoryIconFor({String? slug, String? name, String? icon}) {
  final key = '${slug ?? ''} ${name ?? ''} ${icon ?? ''}'.toLowerCase();
  bool has(List<String> words) => words.any(key.contains);

  if (has(['электрон', 'телефон', 'смартфон', 'гаджет', 'техник', 'computer', 'phone', 'tech'])) {
    return Icons.smartphone_outlined;
  }
  if (has(['недвиж', 'квартир', 'realty', 'estate', 'property'])) {
    return Icons.home_work_outlined;
  }
  if (has(['транспорт', 'авто', 'машин', 'auto', 'car', 'vehicle', 'мото'])) {
    return Icons.directions_car_outlined;
  }
  if (has(['работ', 'ваканс', 'job', 'work', 'резюме'])) {
    return Icons.work_outline;
  }
  if (has(['услуг', 'service', 'мастер', 'ремонт'])) {
    return Icons.handyman_outlined;
  }
  if (has(['личн', 'вещ', 'одежд', 'personal', 'fashion', 'clothes'])) {
    return Icons.checkroom_outlined;
  }
  if (has(['дом', 'сад', 'интерьер', 'мебел', 'home', 'garden', 'furniture'])) {
    return Icons.chair_outlined;
  }
  if (has(['хобби', 'отдых', 'спорт', 'туризм', 'hobby', 'sport', 'rest'])) {
    return Icons.sports_soccer_outlined;
  }
  if (has(['дет', 'kids', 'baby', 'игруш'])) {
    return Icons.child_friendly_outlined;
  }
  if (has(['живот', 'питом', 'pet', 'animal', 'зоо'])) {
    return Icons.pets_outlined;
  }
  if (has(['продукт', 'еда', 'food', 'grocery', 'напит'])) {
    return Icons.shopping_basket_outlined;
  }
  if (has(['бизнес', 'оборуд', 'business', 'equipment', 'промышлен'])) {
    return Icons.business_center_outlined;
  }
  if (has(['красот', 'здоров', 'beauty', 'health', 'медиц'])) {
    return Icons.spa_outlined;
  }
  if (has(['строй', 'материал', 'construction', 'build'])) {
    return Icons.construction_outlined;
  }
  if (has(['книг', 'образован', 'book', 'education', 'курс'])) {
    return Icons.menu_book_outlined;
  }
  if (has(['музык', 'аудио', 'music', 'audio', 'инструмент'])) {
    return Icons.music_note_outlined;
  }
  if (has(['цвет', 'растен', 'flower', 'plant'])) {
    return Icons.local_florist_outlined;
  }
  return Icons.category_outlined;
}

/// Иконки быстрых действий в меню/профиле.
class OkiIcons {
  static const home = Icons.home_outlined;
  static const homeActive = Icons.home_rounded;
  static const shops = Icons.play_circle_outline_rounded;
  static const add = Icons.add_rounded;
  static const messages = Icons.chat_bubble_outline_rounded;
  static const profile = Icons.person_outline_rounded;
  static const profileActive = Icons.person_rounded;
  static const heart = Icons.favorite_border_rounded;
  static const heartActive = Icons.favorite_rounded;
  static const search = Icons.search_rounded;
  static const mapPin = Icons.location_on_outlined;
  static const sliders = Icons.tune_rounded;
  static const bell = Icons.notifications_none_rounded;
  static const star = Icons.star_rounded;
  static const eye = Icons.visibility_outlined;
  static const clock = Icons.schedule_rounded;
  static const share = Icons.ios_share_rounded;
  static const phone = Icons.phone_outlined;
  static const store = Icons.storefront_outlined;
  static const shield = Icons.verified_user_outlined;
  static const chevronRight = Icons.chevron_right_rounded;
  static const arrowRight = Icons.arrow_forward_rounded;
  static const arrowBack = Icons.arrow_back_rounded;
  static const close = Icons.close_rounded;
  static const wallet = Icons.account_balance_wallet_outlined;
  static const forum = Icons.forum_outlined;
  static const pricing = Icons.sell_outlined;
  static const settings = Icons.settings_outlined;
  static const palette = Icons.palette_outlined;
  static const logout = Icons.logout_rounded;
  static const check = Icons.check_rounded;
  static const verified = Icons.verified_rounded;
  static const imageOff = Icons.image_not_supported_outlined;
  static const camera = Icons.photo_camera_outlined;
  static const edit = Icons.edit_outlined;
  static const delete = Icons.delete_outline_rounded;
  static const boost = Icons.trending_up_rounded;
  static const send = Icons.send_rounded;
  static const attach = Icons.attach_file_rounded;
  static const help = Icons.help_outline_rounded;
  static const info = Icons.info_outline_rounded;
  static const document = Icons.description_outlined;
  static const support = Icons.support_agent_rounded;
}
