import urllib.request, urllib.error, re, sys, http.cookiejar
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1'
B='https://www.hdfilmcehennemi.is'
def req(u,cookie=None):
    h={'User-Agent':UA,'Accept':'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8','Accept-Language':'tr-TR,tr;q=0.9','Sec-Fetch-Dest':'document','Sec-Fetch-Mode':'navigate','Sec-Fetch-Site':'none','Upgrade-Insecure-Requests':'1'}
    if cookie: h['Cookie']=cookie
    r=urllib.request.Request(u,headers=h)
    try:
        x=urllib.request.urlopen(r,timeout=25); return x.status,x.headers,x.read().decode('utf8','ignore')
    except urllib.error.HTTPError as e:
        return e.code,e.headers,e.read().decode('utf8','ignore')
s,h,b=req(B+'/')
tk=re.findall(r'__cf_chl_tk=([^"&]+)',b)[0]
print('challenge',s,'tk' , tk[:30])
# For managed challenge, solve via challenge-platform; try robot check and click endpoints
ray=re.findall(r"cRay: '([0-9a-f]+)'",b)[0]
for path in [f'/cdn-cgi/challenge-platform/h/g/orchestrate/chl_page/v1?ray={ray}', f'/cdn-cgi/challenge-platform/h/g/jsd/r/', f'/cdn-cgi/challenge-platform/h/g/check_ct']:
    s2,h2,b2=req(B+path); print(path[:50], s2, len(b2), (h2.get('Set-Cookie') or '')[:120], b2[:100].replace('\n',' '))
print('cookies in challenge html:', re.findall(r'document\.cookie\s*=\s*[^;]{0,120}', b)[:3])
