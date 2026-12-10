import segno, base64, os, json, random
random.seed(7)
frames=[]
for i in range(6):
    payload=base64.b64encode(bytes(random.getrandbits(8) for _ in range(54))).decode()
    q=segno.make(f"MJ1/{i:03d}/{payload}", error='m', version=5, micro=False, boost_error=False)
    rows=[''.join('1' if c else '0' for c in r) for r in q.matrix]
    frames.append(''.join(rows))
print(len(q.matrix), json.dumps(frames)[:80])
open(os.path.join(os.path.dirname(__file__),'frames.json'),'w').write(json.dumps(frames))
