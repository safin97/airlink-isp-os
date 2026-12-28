import {test} from 'node:test';import assert from 'node:assert/strict';import {headingAt,positionAt,shouldSnap} from './motion.mjs';
test('heading crosses north using shortest arc',()=>{assert.equal(headingAt(350,10,.5),0);assert.equal(headingAt(10,350,.5),0)});
test('interpolates GPS and snaps discontinuities',()=>{assert.deepEqual(positionAt({lat:1,lng:2,heading:0},{lat:3,lng:4,heading:90},.5),{lat:2,lng:3,heading:45});assert.equal(shouldSnap({lat:37,lng:42},{lat:38,lng:42}),true)});
