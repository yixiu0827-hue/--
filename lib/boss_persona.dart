/// 角色圖中的人物與職稱。
class PersonaMember {
  final String name;
  final String title;

  const PersonaMember(this.name, this.title);
}

class BossPersona {
  final String id;
  final String name;
  final String portrait;
  final double portraitAspectRatio;
  final String avatar;
  final String video;
  final String introduction;
  final int cost;

  /// 角色週報專用的圖片；沒有時沿用 [portrait]。
  final String? reportPortrait;

  /// 雙人角色各自的姓名與職稱；單人角色留空。
  final List<PersonaMember> members;

  const BossPersona({
    required this.id,
    required this.name,
    required this.portrait,
    required this.portraitAspectRatio,
    required this.avatar,
    required this.video,
    required this.introduction,
    required this.cost,
    this.reportPortrait,
    this.members = const [],
  });

  bool get isDuo => id == 'pearl' || id == 'sailor';
}

const guPersona = BossPersona(
  id: 'gu',
  name: '顧北辰',
  portrait: 'assets/boss_ceo.jpg',
  portraitAspectRatio: 922 / 1152,
  avatar: 'assets/boss_portrait.jpg',
  video: 'assets/video/media1.mp4',
  introduction: '做事俐落，會提醒你先完成最重要的事。',
  cost: 0,
  reportPortrait: 'assets/顧北辰角色週報.jpeg',
);

const baiPersona = BossPersona(
  id: 'bai',
  name: '白景川',
  portrait: 'assets/白景川.jpg',
  portraitAspectRatio: 1728 / 2304,
  avatar: 'assets/白景川.jpg',
  video: 'assets/白景川入場動畫.mp4',
  introduction: '說話溫柔，陪你按自己的步調完成每件事。',
  cost: 50,
);

const pearlPersona = BossPersona(
  id: 'pearl',
  name: '真珠美人魚',
  portrait: 'assets/真珠美人魚.jpg',
  portraitAspectRatio: 1323 / 2304,
  avatar: 'assets/真珠美人魚.jpg',
  video: 'assets/吳凱雯徐浩軒.mp4',
  introduction: '全球形象部總監兼現任總裁第一夫人與創意行銷部首席總監搭檔，陪你一起完成今天的安排。',
  cost: 50,
  members: [
    PersonaMember('吳凱雯', '全球形象部總監兼現任總裁第一夫人'),
    PersonaMember('徐浩軒', '創意行銷部首席總監'),
  ],
);

const sailorPersona = BossPersona(
  id: 'sailor',
  name: '美少女戰士',
  portrait: 'assets/美少女戰士.jpg',
  portraitAspectRatio: 3 / 4,
  avatar: 'assets/美少女戰士.jpg',
  video: 'assets/陳心瑀林奕秀.mp4',
  introduction: '企劃部總監與研發部首席總監攜手陪你，把今天的待辦一件件完成。',
  cost: 50,
  members: [
    PersonaMember('陳心瑀', '企劃部總監'),
    PersonaMember('林奕秀', '研發部首席總監'),
  ],
);

const bossPersonas = [guPersona, baiPersona, pearlPersona, sailorPersona];

BossPersona personaById(String? id) => bossPersonas.firstWhere(
  (persona) => persona.id == id,
  orElse: () => guPersona,
);

class PersonaProgress {
  final int coins;
  final Set<String> owned;
  final String selected;

  const PersonaProgress({
    this.coins = 0,
    this.owned = const {'gu'},
    this.selected = 'gu',
  });
}
