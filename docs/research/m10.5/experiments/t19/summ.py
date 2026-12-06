import xml.etree.ElementTree as ET,glob,sys
def load(tag):
    r={}
    for f in glob.glob(f'gut_{tag}/s*.xml'):
        for ts in ET.parse(f).getroot().iter('testsuite'):
            n=ts.get('name').split('/')[-1]
            r[n]=sum(1 for tc in ts.iter('testcase') if tc.find('failure') is not None or tc.find('error') is not None)
    return r
a,b=load(sys.argv[1]),load(sys.argv[2])
for n in sorted(set(a)|set(b)):
    if a.get(n,0) or b.get(n,0): print(f"{n:50s} {sys.argv[1]}={a.get(n,'-')} {sys.argv[2]}={b.get(n,'-')}")
print("files",len(a),len(b))
