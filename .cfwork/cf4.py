import urllib.request, urllib.error, re
UA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1'
B='https://www.hdfilmcehennemi.is'
def req(u,cookie=None,method='GET',body=None,ct=None):
    h={'User-Agent':UA,'Accept':'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8','Accept-Language':'tr-TR,tr;q=0.9'}
    if cookie: h['Cookie']=cookie
    if ct: h['Content-Type']=ct
    r=urllib.request.Request(u,headers=h,method=method,data=body)
    try:
        x=urllib.request.urlopen(r,timeout=25); return x.status,x.headers,x.read().decode('utf8','ignore')
    except urllib.error.HTTPError as e:
        return e.code,e.headers,e.read().decode('utf8','ignore')
s,h,b=req(B+'/')
ray=re.findall(r"cRay: '([0-9a-f]+)'",b)[0]
s2,h2,js=req(f'{B}/cdn-cgi/challenge-platform/h/g/orchestrate/chl_page/v1?ray={ray}')
# second-stage js: maybe contains form submit to /cdn-cgi/challenge-platform/.../v1/...
print(len(js), re.findall(r'/cdn-cgi/challenge-platform/[a-zA-Z0-9/_-]+', js)[:10])
# try fetching the orchestrate page for h/g/ (not h/g/orchestrate which we did) etc.
for p in ['/cdn-cgi/challenge-platform/h/g/orchestrate/chl_page/v1','/cdn-cgi/challenge-platform/h/g','/cdn-cgi/challenge-platform/h/b/orchestrate/chl_page/v1']:
    s3,h3,b3=req(B+p+'?ray='+ray); print(p,s3,len(b3),b3[:80].replace('\n',' '))
