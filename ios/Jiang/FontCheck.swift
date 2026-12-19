#if DEBUG
  import SwiftUI
  struct FontCheck: View {
    var body: some View {
      let font = UIFont(name: HandFont.name, size: 17)
      let characters =
        "0123456789:.ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz·…、。一丈三上下不与专两个中为主久么乐九也习书买了事于云亮亲人什今从他以们任休会伴但位低住体你例侣保信候值做停健儿充先克入全公共关兴其再写冲准凌出分到刻前加务动勇包区匿午半历压原厨去又友发取口句叫可右吃吉同名后向吧听和咖哥哭唯唱啡喜喝回图在场坐坚填外多夜天太夫失头奖女奶她好妻始姐婆子字存学孩它守完实宠家容宽对小就山左己已布帅帧常干序度开弃弄录影往径很心忙快息情想慢懂成我或戴房扁手打扫批找投抖折抬抱括拾持挂按换接插搬摆收改放效敢整文方日早时明易星春是晨曲最月有朋服朝期未本机权束条来松板枚架柔标样框案梦植概次欢歌正步段比气水汤汽没沿法注洗活浅测消淡深清温满灯点烦煮熬爬爱片版牌状狗猫率现班球琴瓶生用由电男画界的直相看真眠着睡短码碗示秒移程稍空章等答简算系累纸线细终经绕给统绣绪绳置美翻老考耕职胳脑膊自航色花英茶草菜落藏蛋行要见观角计订认让议记论设词试话语说读课豆走起跑跟路身躺转载边过迈运近返还这连迹送透逐道邮部都配采里针钩铺错长门闭间阅阳陌限陪随难雨露靠面音页顶项顺顿颁题风飞饭馆高麦！，：？"
      let missing = HandFont.missing(in: characters)
      VStack(spacing: 20) {
        Text(font?.fontName == HandFont.name ? "font-loaded" : "font-missing")
        Text(missing.isEmpty ? "glyphs-complete" : String(missing))
        Text("给它起个名字").hand(28)
        Text("今天，说一句").hand(28)
        Text("今天在图书馆坐了一天").hand(21)
        Text("02:31:49").hand(34)
        Text("又活过一天奖").hand(34)
      }
    }
  }
#endif
