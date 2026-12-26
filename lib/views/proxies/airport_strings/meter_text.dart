// Generated from the adjacent ARB files by tool/generate_airport_strings.dart.
class MeterText {
  const MeterText(this.language);
  final String language;
  String get title => switch (language) {
    'zh' => '机场流量',
    'ja' => 'プロバイダー通信量',
    'ru' => 'Трафик провайдеров',
    _ => 'Provider usage',
  };
  String get note => switch (language) {
    'zh' => '仅查询官方流量，不更新节点。查询失败时显示上次记录。',
    'ja' => '通信量のみを照会します。失敗した場合は前回の値を表示します。',
    'ru' => 'Проверка не меняет узлы. При ошибке сохраняются прошлые данные.',
    _ =>
      'Usage checks never update nodes. Failed checks keep the last reading.',
  };
  String get add => switch (language) {
    'zh' => '添加机场',
    'ja' => 'プロバイダーを追加',
    'ru' => 'Добавить провайдера',
    _ => 'Add provider',
  };
  String get edit => switch (language) {
    'zh' => '修改流量查询链接',
    'ja' => '照会リンクを変更',
    'ru' => 'Изменить ссылку',
    _ => 'Edit usage URL',
  };
  String get link => switch (language) {
    'zh' => '流量查询链接',
    'ja' => '照会リンク',
    'ru' => 'Ссылка на статистику',
    _ => 'Usage URL',
  };
  String get hint => switch (language) {
    'zh' => '使用官方 HTTPS 订阅链接。链接和流量记录将随完整备份保存。',
    'ja' => '公式 HTTPS 購読リンクを入力してください。リンクと通信量は完全バックアップに含まれます。',
    'ru' =>
      'Укажите официальную HTTPS-ссылку подписки. Полная копия содержит ссылку и данные.',
    _ =>
      'Use the official HTTPS subscription URL. Full backups include this URL and its last reading.',
  };
  String get invalid => switch (language) {
    'zh' => '请检查名称和 HTTPS 链接，机场名称不能重复。',
    'ja' => '名前の重複と HTTPS リンクを確認してください。',
    'ru' => 'Проверьте HTTPS-ссылку и уникальность имени.',
    _ => 'Check the HTTPS URL and use a unique name.',
  };
  String get error => switch (language) {
    'zh' => '无法读写流量记录',
    'ja' => '記録にアクセスできません',
    'ru' => 'Ошибка доступа к данным',
    _ => 'Cannot access saved usage',
  };
  String get cached => switch (language) {
    'zh' => '查询失败 · 上次记录',
    'ja' => '取得失敗 · 前回の記録',
    'ru' => 'Ошибка · прошлые данные',
    _ => 'Offline · last reading',
  };
  String get failed => switch (language) {
    'zh' => '未获取到流量',
    'ja' => '通信量を取得できません',
    'ru' => 'Нет данных',
    _ => 'Usage unavailable',
  };
  String get stamp => switch (language) {
    'zh' => '更新于',
    'ja' => '更新日時',
    'ru' => 'Обновлено',
    _ => 'Updated',
  };
  String get remove => switch (language) {
    'zh' => '删除查询链接及记录？节点配置不受影响。',
    'ja' => 'リンクと記録を削除しますか？ノードは変更されません。',
    'ru' => 'Удалить ссылку и данные? Узлы сохранятся.',
    _ => 'Remove this URL and reading? Nodes will not change.',
  };
  String get show => switch (language) {
    'zh' => '显示链接',
    'ja' => 'リンクを表示',
    'ru' => 'Показать ссылку',
    _ => 'Show URL',
  };
  String get hide => switch (language) {
    'zh' => '隐藏链接',
    'ja' => 'リンクを隠す',
    'ru' => 'Скрыть ссылку',
    _ => 'Hide URL',
  };
  String get history => switch (language) {
    'zh' => '历史记录',
    'ja' => '保存済み',
    'ru' => 'Сохранено',
    _ => 'Saved reading',
  };
}
