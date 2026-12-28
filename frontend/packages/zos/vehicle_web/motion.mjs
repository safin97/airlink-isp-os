export function headingAt(a,b,t){return ((a+(((b-a+540)%360)-180)*t)%360+360)%360;}
export function positionAt(a,b,t){return {lat:a.lat+(b.lat-a.lat)*t,lng:a.lng+(b.lng-a.lng)*t,heading:headingAt(a.heading||0,b.heading||0,t)};}
export function shouldSnap(a,b){return !a || Math.abs(a.lat-b.lat)+Math.abs(a.lng-b.lng)>.004;}
