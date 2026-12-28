import urllib.request, urllib.error, re, sys
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1'
H={'User-Agent':UA,'Accept':'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8','Accept-Language':'tr-TR,tr;q=0.9','Sec-Fetch-Dest':'document','Sec-Fetch-Mode':'navigate','Sec-Fetch-Site':'none','Upgrade-Insecure-Requests':'1'}
def get(u,cookie=None,extra=None):
    h=dict(H)
    if cookie: h['Cookie']=cookie
    if extra: h.update(extra)
    r=urllib.request.Request(u,headers=h)
    try:
        x=urllib.request.urlopen(r,timeout=25); return x.status,dict(x.headers),x.read().decode('utf8','ignore')
    except urllib.error.HTTPError as e:
        return e.code,dict(e.headers),e.read().decode('utf8','ignore')
s,h,b=get('https://www.hdfilmcehennemi.is/'); print('home',s,len(b), re.findall(r'<title>([^<]*)',b)[:1], h.get('Set-Cookie'))
# challenge token
tk=re.findall(r'__cf_chl_tk=([^"&]+)',b)
print('tk',tk[:1])
if h.get('Set-Cookie'): print('sc',h['Set-Cookie'][:300])
s2,h2,b2=get('https://www.hdfilmcehennemi.is/robots.txt'); print('robots',s2,len(b2),b2[:80].replace('\n',' '))
