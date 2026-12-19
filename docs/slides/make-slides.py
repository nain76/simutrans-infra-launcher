# 使い方: python3 -I docs/slides/make-slides.py docs/slides （SVGを書き出す。PNGはブラウザで1920x1080に表示して保存する）
# スライド用の構成図（16:9、1920x1080）を3枚作る。box() は見出しと行から高さを決める
import html, sys
OUT = sys.argv[1]
C = dict(bg='#ffffff', fg='#1d2329', muted='#4f5a65', line='#b9c2ca',
         client='#2563a8', client_bg='#eaf1fa', net='#5b6570', net_bg='#eef0f2',
         vps='#2e7d4f', vps_bg='#f0f7f2', win='#0f6e83', win_bg='#e8f4f6', step='#d9730d')
FONT = "'IBM Plex Sans JP','Noto Sans CJK JP','Hiragino Sans','Yu Gothic UI',sans-serif"
MONO = "'JetBrains Mono','Noto Sans Mono CJK JP','Consolas',monospace"

class Svg:
    def __init__(s): s.p = []
    def add(s, x): s.p.append(x)
    def zone(s, x, y, w, h, title, color, bg, dash=False, sub=''):
        d = ' stroke-dasharray="10 7"' if dash else ''
        s.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="14" fill="{bg}" stroke="{color}" stroke-width="3"{d}/>')
        s.add(f'<text x="{x+24}" y="{y+50}" font-family="{FONT}" font-size="34" font-weight="700" fill="{color}">{html.escape(title)}</text>')
        if sub:
            s.add(f'<text x="{x+24}" y="{y+86}" font-family="{FONT}" font-size="22" fill="{C["muted"]}">{html.escape(sub)}</text>')
    def box(s, x, y, w, title, lines=(), size=26, tsize=30, accent=None, gap=None):
        gap = gap or int(size * 1.5)
        h = 28 + tsize + 14 + gap * len(lines) + 6
        stroke = accent or C['line']; sw = 3 if accent else 2
        s.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="#fff" stroke="{stroke}" stroke-width="{sw}"/>')
        s.add(f'<text x="{x+22}" y="{y+18+tsize}" font-family="{FONT}" font-size="{tsize}" font-weight="700" fill="{C["fg"]}">{html.escape(title)}</text>')
        yy = y + 18 + tsize + 14
        for ln in lines:
            mono = ln.startswith('`'); t = ln.strip('`')
            indent = len(t) - len(t.lstrip(' ')); t = t.lstrip(' ')
            fam = MONO if mono else FONT; fill = C['fg'] if mono else C['muted']
            fs = size - 2 if mono else size
            s.add(f'<text x="{x+22+indent*14}" y="{yy+gap-10}" font-family="{fam}" font-size="{fs}" fill="{fill}" xml:space="preserve">{html.escape(t)}</text>')
            yy += gap
        return h
    def arrow(s, pts, soft=False, both=False):
        d = 'M' + ' L'.join(f'{a},{b}' for a, b in pts)
        col = C['muted'] if soft else C['fg']; m = 'ms' if soft else 'm'
        dash = ' stroke-dasharray="9 7"' if soft else ''
        start = f' marker-start="url(#{m})"' if both else ''
        s.add(f'<path d="{d}" fill="none" stroke="{col}" stroke-width="{3 if not soft else 2.5}"{dash}{start} marker-end="url(#{m})"/>')
    def step(s, x, y, n):
        s.add(f'<circle cx="{x}" cy="{y}" r="22" fill="{C["step"]}"/><text x="{x}" y="{y+9}" text-anchor="middle" font-family="{FONT}" font-size="26" font-weight="700" fill="#fff">{n}</text>')
    def label(s, x, y, t, size=24, weight=500, color=None, bg=False):
        if bg:
            s.add(f'<rect x="{x-6}" y="{y-size}" width="{len(t)*size*0.75+12}" height="{size+12}" fill="#fff" opacity="0.92"/>')
        s.add(f'<text x="{x}" y="{y}" font-family="{FONT}" font-size="{size}" font-weight="{weight}" fill="{color or C["fg"]}">{html.escape(t)}</text>')
    def save(s, name):
        head = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1920 1080" width="1920" height="1080">
<defs><marker id="m" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{C['fg']}"/></marker>
<marker id="ms" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="5.5" markerHeight="5.5" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{C['muted']}"/></marker></defs>
<rect width="1920" height="1080" fill="{C['bg']}"/>'''
        open(f'{OUT}/{name}.svg', 'w', encoding='utf-8').write(head + '\n'.join(s.p) + '</svg>')

# ---------- 1枚目: 全体 ----------
s = Svg()
s.zone(30, 30, 590, 850, '友人のPC', C['client'], C['client_bg'])
s.zone(650, 30, 330, 850, 'インターネット', C['net'], C['net_bg'], dash=True)
s.zone(1010, 30, 880, 850, 'VPS（Windows Server）', C['vps'], C['vps_bg'])
s.box(55, 110, 540, 'ランチャー', ['署名とSHA256を確かめて同期', '稼働確認、simutransの起動'], accent=C['client'])
s.box(55, 300, 540, 'ダウンロード先', ['`C:\\Simutrans_Launcher\\', 'サーバーごとに1フォルダを更新'])
s.box(55, 500, 540, '遊ぶ人', ['確認コードを手で入力して登録'])
s.box(55, 720, 540, 'simutrans（クライアント）', ['サーバーへ直接つなぐ'])
s.box(670, 290, 290, "Let's Encrypt", ['HTTPSの証明書'])
s.box(670, 425, 290, '管理者のPC', ['鍵のバックアップ'])
s.box(670, 575, 290, 'Discord（DM）', ['配信とは別の経路'])
s.box(1035, 110, 410, 'IIS（配信だけ）', ['HTTPS 8443', '読み出しだけを許可'], accent=C['win'])
s.box(1035, 300, 410, '公開フォルダ', ['署名つきサーバーリスト', 'pakset、本体、追加分', 'ファイル一覧（SHA256）'])
s.box(1035, 720, 410, 'simutransサーバー', ['サーバーごとにポート'], accent=C['win'])
s.box(1475, 110, 390, '公開の道具', ['server-setupのスクリプト', 'サーバー管理ツール', '公開し直す、署名する'], accent=C['win'])
s.box(1475, 340, 390, '署名の鍵', ['DPAPIで暗号化'])
s.box(1475, 500, 390, 'サーバーのフォルダ', ['本体、pakset', '連動盤など追加分'])
# 1 公開
s.arrow([(1475, 250), (1460, 250), (1460, 400), (1448, 400)]); s.step(1460, 325, 1)
s.arrow([(1670, 340), (1670, 312)])
s.arrow([(1865, 580), (1878, 580), (1878, 200), (1868, 200)])
s.arrow([(1240, 300), (1240, 272)])
s.arrow([(1475, 620), (1460, 620), (1460, 780), (1448, 780)], soft=True)
# 2 伝える
s.arrow([(815, 543), (815, 573)]); s.arrow([(670, 600), (598, 600)]); s.step(632, 600, 2)
# 3 取得
s.arrow([(595, 165), (1032, 165)]); s.step(632, 165, 3); s.label(670, 150, 'HTTPS 8443', 24)
# 4 稼働確認
s.arrow([(595, 245), (995, 245), (995, 760), (1032, 760)]); s.step(632, 245, 4); s.label(670, 232, '稼働確認', 24)
# 5 接続
s.arrow([(595, 800), (1032, 800)]); s.step(632, 800, 5); s.label(670, 788, 'ゲームの通信', 24)
steps = [('1', '公開する', '管理者が公開し直すと、公開フォルダに置いて署名する'),
         ('2', '伝える', 'アドレスと確認コードを、配信とは別の経路で伝える'),
         ('3', '取得する', 'ランチャーが署名とSHA256を確かめてから置く'),
         ('4', '稼働確認', '1分ごとにサーバーのポートへつなぐ'),
         ('5', '接続する', 'simutransがサーバーへ直接つなぐ')]
for i, (n, h, t) in enumerate(steps):
    x = 40 if i < 3 else 990; y = 935 + (i % 3) * 48
    s.step(x + 22, y - 9, n); s.label(x + 58, y, h, 26, 700); s.label(x + 58 + 130, y, t, 24, 400, C['muted'])
s.save('slide1-overview')

# ---------- 2枚目: 友人のPC ----------
s = Svg()
s.zone(30, 30, 1450, 1020, '友人のPC（Windows）', C['client'], C['client_bg'])
s.zone(1510, 30, 380, 1020, 'VPS', C['vps'], C['vps_bg'])
s.box(55, 110, 640, 'Simutrans_Launcher.exe', ['サーバーリストの署名を確かめる', 'ファイル一覧と各ファイルのSHA256を照合',
      '変わったファイルだけを落とす', '1分ごとに稼働確認', 'プレイヤー名をsimuconf.tabに書く', '-noaddons を付けて起動'], accent=C['client'])
s.box(55, 535, 640, '遊ぶ人', ['確認コードを手で入力して登録', '本体の初回起動時に配布元を承認'])
s.box(55, 735, 640, 'ランチャーのデータ', ['`%LOCALAPPDATA%\\InfraLauncher\\', 'settings.json（登録した公開鍵）', 'installed.json、logs\\sync.log'])
s.box(730, 110, 725, 'ダウンロード先', ['`C:\\Simutrans_Launcher\\', '`  friends-a-3f9k2a\\   本番', '`    sim-WinGDI64-OTRPv62_0_3.exe',
      '`    config\\simuconf.tab', '`    pak.NSOTRP32\\', '`    interlockingpanel\\', '`  test-3f9k2a\\        テスト'], size=26)
s.box(730, 535, 725, '更新のしかた', ['サーバーごとに1つのフォルダを差分で更新', '版が変わってもフォルダは増えない',
      'simuconf.tabは同期で上書きしない', '古い版のフォルダは確認してから片付け', 'セーブなど自分で置いたファイルは消さない'])
s.box(730, 880, 725, 'simutrans（クライアント）', ['ランチャーが起動し、サーバーへ直接つなぐ'])
s.box(1530, 110, 340, '配信（IIS）', ['HTTPS 8443', 'リスト、署名、', 'ファイル'], accent=C['win'])
s.box(1530, 880, 340, 'simutrans', ['サーバー'], accent=C['win'])
s.arrow([(1530, 200), (1490, 200), (1490, 98), (380, 98), (380, 108)])
s.label(760, 88, 'HTTPSで取得', 24, 500, C['fg'])
s.arrow([(695, 250), (728, 250)])
s.arrow([(1455, 950), (1528, 950)])
s.save('slide2-client')

# ---------- 3枚目: サーバー ----------
s = Svg()
s.zone(30, 30, 1860, 950, 'VPS（Windows Server 2019以降）', C['vps'], C['vps_bg'], sub='パケットフィルターとWindowsファイアウォールで、必要なポートだけ許可')
s.box(55, 130, 560, 'IIS サイト simutrans-dist', ['HTTP 8080 / HTTPS 8443', '静的ファイルだけを配る', 'GET・HEAD以外は拒否', 'フォルダ一覧の表示はオフ'], accent=C['win'])
s.box(55, 470, 560, 'win-acme', ["Let's Encryptの証明書を取得", 'タスクで自動更新（80番で確認）'])
s.box(55, 720, 560, 'simutransサーバー（複数可）', ['サーバーごとにポートを分ける', '例: 13353、8634'], accent=C['win'])
s.box(660, 130, 600, '公開フォルダ', ['`C:\\simutrans-dist\\', '`  list-xxxxxxxxxx.json', '`  list-xxxxxxxxxx.sig.json',
      '`  pak.NSOTRP32-xxxxxxxx\\', '`  engine\\<版>\\', '`  web.config'])
s.box(660, 570, 600, 'サーバーのフォルダ', ['`C:\\NANSSC3FP2\\        本番', '`C:\\NANS_CC_test_…\\  テスト', '本体exe、config、pakset', '連動盤など追加で配るもの'])
s.box(1305, 130, 560, 'server-setup（PowerShell 5.1）', ['`Setup-Server.bat', '`Add-Server.bat', '`Publish-Pakset.bat', '`Enable-Https.bat',
      '`Manage-SigningKey.bat', '`Rename-ServerList.bat', '`Edit-EngineFiles.ps1'], accent=C['win'], gap=36)
s.box(1305, 500, 560, 'サーバー管理ツール', ['公開し直すサーバーと対象を選ぶ', '追加で配るものを選ぶ', 'お知らせ、メンテナンス中'])
s.box(1305, 730, 560, '署名の鍵と設定', ['`signing-key.dat（DPAPI）', '`publish-settings.json', '`engine-extras.json'])
s.arrow([(1305, 300), (1262, 300)])
s.arrow([(660, 300), (617, 300)])
s.arrow([(1260, 620), (1283, 620), (1283, 400), (1303, 400)]); 
s.arrow([(1585, 500), (1585, 462)])
s.arrow([(1585, 730), (1585, 697)])
s.arrow([(660, 700), (640, 700), (640, 800), (617, 800)], soft=True)
s.label(55, 1010, 'スクリプトはサーバーのフォルダを読み、公開フォルダに置いて署名する。IISは公開フォルダを配るだけ。管理ツールはスクリプトを呼ぶ。', 24, 400, C['muted'])
s.save('slide3-server')
