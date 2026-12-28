// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// Bounded runs of positions and layers. Every call returns raw residuals and the full KV update.
contract MintDriver {
    fallback() external {
        assembly {
            // Only the NFT's static entrypoint supplies the canonical directory.
            function page(k) -> a {
                mstore(0,shl(224,0x5c3e9cc2))
                mstore(4,k)
                if iszero(staticcall(gas(),caller(),0,36,0,32)) { revert(0,0) }
                a:=mload(0)
                if or(iszero(eq(returndatasize(),32)),iszero(a)) { revert(0,0) }
            }
            function dload(off,len,dst) {
                for {} gt(len,0) {} {
                    let o:=mod(off,24575)
                    let n:=sub(24575,o)
                    if gt(n,len) {n:=len}
                    let a:=page(add(2,div(off,24575)))
                    if lt(extcodesize(a),add(add(o,n),1)) { revert(0,0) }
                    extcodecopy(a,dst,add(o,1),n)
                    off:=add(off,n) dst:=add(dst,n) len:=sub(len,n)
                }
            }
            function i16(src, i) -> v { v := signextend(1, shr(240, mload(add(src, shl(1, i))))) }
            function isqrt(x) -> y {
                if iszero(x) { leave }
                let b := 0
                for { let z := x } gt(z, 0) { z := shr(1, z) } { b := add(b, 1) }
                y := shl(shr(1, add(b, 1)), 1)
                for {} 1 {} {
                    let z := shr(1, add(y, div(x, y)))
                    if iszero(lt(z, y)) { break }
                    y := z
                }
            }
            function clamp16(v) -> t {
                t := v
                if slt(t, sub(0, 32768)) { t := sub(0, 32768) }
                if sgt(t, 32767) { t := 32767 }
            }
            function expert(id) {
                let dir:=page(1)
                if iszero(eq(extcodesize(dir),8193)) { revert(0,0) }
                extcodecopy(dir,0x700,add(1,shl(3,id)),8)
                let rec:=shr(192,mload(0x700))
                let start:=shr(48,rec)
                let width:=and(shr(32,rec),65535)
                let up:=byte(29,rec)
                let kid:=byte(28,rec)
                let down:=and(rec,32767)
                let wide:=and(shr(15,rec),1)
                if or(or(lt(width,32),gt(width,1408)),and(width,7)) {revert(0,0)}
                let per:=div(24575,add(width,add(4,wide)))
                if or(sub(up,div(add(46,width),47)),sub(down,div(add(511,per),per))) {revert(0,0)}
                readRows(start,up,47,0x1000,2080,0x8000,page(567),516)
                upPack(width)
                readRows(add(start,up),down,per,0x2000,add(32,shl(2,width)),0x8000,page(add(567,kid)),add(width,add(4,wide)))
            }
            function callRaw(base,n,per,cd,cds,outp) {
                readRows(base,n,per,cd,cds,outp,page(0),517)
            }
            function readRows(base,n,per,cd,cds,outp,reader,stride) {
                let m:=sub(cd,32)
                for {let c:=0} lt(c,n) {c:=add(c,1)} {
                    let a:=page(add(base,c))
                    mstore(m,a)

                    let size:=extcodesize(a)
                    if or(lt(size,add(1,stride)),gt(size,24576)) {revert(0,0)}
                    if mod(sub(size,1),stride) {revert(0,0)}
                    let rows:=div(sub(size,1),stride)
                    if and(lt(add(c,1),n),iszero(eq(rows,per))) {revert(0,0)}
                    if iszero(staticcall(gas(),reader,m,add(32,cds),add(outp,shl(5,mul(per,c))),shl(5,per))) {revert(0,0)}
                    if iszero(eq(returndatasize(),shl(5,rows))) {revert(0,0)}
                }
            }
            // RMSNorm of H with gains row g -> packed calldata at dst
            function rmsPack(g, dst) {
                dload(add(2446416, mul(g, 1024)), 1024, 0x28000)
                let ss := 0
                for { let o := 0x4000 } lt(o, 0x8000) { o := add(o, 32) } { let h := mload(o) ss := add(ss, mul(h, h)) }
                let r := isqrt(div(ss, 512))
                if iszero(r) { r := 1 }
                let s := 0
                for { let j := 0 } lt(j, 64) { j := add(j, 1) } {
                    let w := 0
                    {
                        let i := add(shl(3, j), 0)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 0)), t))
                    }
                    {
                        let i := add(shl(3, j), 1)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 1)), t))
                    }
                    {
                        let i := add(shl(3, j), 2)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 2)), t))
                    }
                    {
                        let i := add(shl(3, j), 3)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 3)), t))
                    }
                    {
                        let i := add(shl(3, j), 4)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 4)), t))
                    }
                    {
                        let i := add(shl(3, j), 5)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 5)), t))
                    }
                    {
                        let i := add(shl(3, j), 6)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 6)), t))
                    }
                    {
                        let i := add(shl(3, j), 7)
                        let t := add(sdiv(mul(mload(add(0x4000, shl(5, i))), i16(0x28000, i)), r), 32768)
                        t := mul(t, sgt(t, 0))
                        t := sub(t, mul(sub(t, 65535), gt(t, 65535)))
                        w := or(w, shl(shl(5, sub(7, 7)), t))
                    }
                    s := add(s, w)
                    mstore(add(dst, shl(5, add(j, 1))), w)
                }
                mstore(dst, shl(7, shr(224, mul(s, 0x100000001000000010000000100000001000000010000000100000001))))
            }
            function packQ(src, dst) {
                let s := 0
                for { let w := 0 } lt(w, 16) { w := add(w, 1) } {
                    let word := 0
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 0))))), 32768)
                        s := add(s, t)
                        let sh := shl(6, 0)
                        
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 1))))), 32768)
                        s := add(s, t)
                        let sh := shl(6, 1)
                        
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 2))))), 32768)
                        s := add(s, t)
                        let sh := shl(6, 2)
                        
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 3))))), 32768)
                        s := add(s, t)
                        let sh := shl(6, 3)
                        
                        word := or(word, shl(sh, t))
                    }
                    mstore(add(dst, shl(5, w)), word)
                }
                mstore(add(dst, shl(5, 16)), sub(shl(15, s), shl(30, 64)))
            }
            function packK(src, dst) {
                
                for { let w := 0 } lt(w, 16) { w := add(w, 1) } {
                    let word := 0
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 0))))), 32768)
                        
                        
                        let sh := shl(6, sub(3, 0))
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 1))))), 32768)
                        
                        
                        let sh := shl(6, sub(3, 1))
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 2))))), 32768)
                        
                        
                        let sh := shl(6, sub(3, 2))
                        word := or(word, shl(sh, t))
                    }
                    {
                        let t := add(clamp16(mload(add(src, shl(5, add(shl(2, w), 3))))), 32768)
                        
                        
                        let sh := shl(6, sub(3, 3))
                        word := or(word, shl(sh, t))
                    }
                    mstore(add(dst, shl(5, w)), word)
                }
            }
            function packV(src, dst) {
                for { let w := 0 } lt(w, 8) { w := add(w, 1) } {
                    let word := 0
                    {
                        word := or(word, shl(shl(5, 0), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 0))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 1), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 1))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 2), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 2))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 3), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 3))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 4), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 4))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 5), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 5))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 6), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 6))))), 32768)))
                    }
                    {
                        word := or(word, shl(shl(5, 7), add(clamp16(mload(add(src, shl(5, add(shl(3, w), 7))))), 32768)))
                    }
                    mstore(add(dst, shl(5, w)), word)
                }
            }
            // raw q/k/v of the current position (T) -> q lanes and this position's K/V block kb
            function packQKV(kb, withQ) {
                for { let hh := 0 } lt(hh, 8) { hh := add(hh, 1) } {
                    let r0 := mul(hh, 64)
                    if withQ { packQ(add(0x8000, shl(5, r0)), add(0x2A400, mul(hh, 544))) }
                    packK(add(0x8000, shl(5, add(512, r0))), add(kb, mul(hh, 544)))
                    packV(add(0x8000, shl(5, add(1024, r0))), add(kb, add(4352, shl(5, mul(hh, 8)))))
                }
            }
            // Fold four 64-bit-lane words, or two 32-bit-lane words. Each lane holds only 16 payload bits.
            function compact(dst) {
                for { let h := 0 } lt(h, 8) { h := add(h, 1) } {
                    let k := add(0x30000, mul(h,544))
                    let v := add(0x31100, shl(8,h))
                    for { let i := 0 } lt(i,128) { i := add(i,32) } {
                        mstore(add(dst,i),or(or(shl(48,mload(k)),shl(32,mload(add(k,32)))),or(shl(16,mload(add(k,64))),mload(add(k,96)))))
                        mstore(add(add(dst,1024),i),or(mload(v),shl(16,mload(add(v,32)))))
                        k := add(k,128) v := add(v,64)
                    }
                    dst := add(dst,128)
                }
            }
            function scores(hh, p, l) -> mx {
                let qb := add(0x2A400, mul(hh,544))
                let qc := mload(add(qb,512))
                let mask := 0x000000000000ffff000000000000ffff000000000000ffff000000000000ffff
                mx := sub(0, shl(200,1))
                let kh := add(0x40000,shl(7,hh))
                for { let j := 0 } iszero(gt(j,p)) { j := add(j,1) } {
                    let d := 0
                    let ks := 0
                    for { let o := 0 } lt(o,512) { o := add(o,128) } {
                        let w := mload(add(kh,shr(2,o)))
                        let a := and(shr(48,w),mask)
                        let b := and(shr(32,w),mask)
                        let c := and(shr(16,w),mask)
                        let z := and(w,mask)
                        ks := add(ks,add(add(a,b),add(c,z)))
                        let qa := add(qb,o)
                        d := add(d,add(add(shr(192,mul(mload(qa),a)),shr(192,mul(mload(add(qa,32)),b))),
                                     add(shr(192,mul(mload(add(qa,64)),c)),shr(192,mul(mload(add(qa,96)),z)))))
                    }
                    let sumK := shr(192,mul(ks,0x1000000000000000100000000000000010000000000000001))
                    let val := sar(24,add(mul(sub(sub(d,qc),shl(15,sumK)),2048),8388608))
                    mstore(add(0x2B800,shl(5,j)),val)
                    if sgt(val,mx) { mx := val }
                    kh := add(kh,2048)
                }
            }
            function softmax(p, mx) -> tot {
                for { let sp := 0x2B800 } iszero(gt(sp, add(0x2B800, shl(5, p)))) { sp := add(sp, 32) } {
                    let u := shr(10, mul(sub(mx, mload(sp)), 369))
                    let e := shr(shr(8, u), mload(add(0x28400, shl(5, and(u, 255)))))
                    mstore(sp, e)
                    tot := add(tot, e)
                }
            }
            function packO(acc, corr, dst) -> s {
                let word := 0
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 0), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 0)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 1), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 1)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 2), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 2)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 3), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 3)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 4), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 4)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 5), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 5)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 6), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 6)), t))
                }
                {
                    let t := add(sar(16, sub(and(shr(shl(5, 7), acc), 0xffffffff), corr)), 32768)
                    if slt(t, 0) { t := 0 }
                    if gt(t, 65535) { t := 65535 }
                    s := add(s, t)
                    word := or(word, shl(shl(5, sub(7, 7)), t))
                }
                mstore(dst, word)
            }
            // attention output of head hh -> calldata A words 1 + hh*HD/8 .. as packed (o + 32768); returns their sum
            function av(hh, p, l, tot) -> s {
                for { let w := 0 } lt(w, 8) { w := add(w, 1) } { mstore(add(0x2B500, shl(5, w)), 0) }
                let asum := 0
                for { let j := 0 } iszero(gt(j, p)) { j := add(j, 1) } {
                    let vb := add(add(0x40400,shl(7,hh)),shl(11,j))
                    let a := div(shl(16, mload(add(0x2B800, shl(5, j)))), tot)
                    asum := add(asum, a)
                    let mask := 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff
                    {
                        let v := mload(add(vb,0))
                        mstore(177408,add(mload(177408),mul(a,and(mask,v))))
                        mstore(177440,add(mload(177440),mul(a,and(mask,shr(16,v)))))
                    }
                    {
                        let v := mload(add(vb,32))
                        mstore(177472,add(mload(177472),mul(a,and(mask,v))))
                        mstore(177504,add(mload(177504),mul(a,and(mask,shr(16,v)))))
                    }
                    {
                        let v := mload(add(vb,64))
                        mstore(177536,add(mload(177536),mul(a,and(mask,v))))
                        mstore(177568,add(mload(177568),mul(a,and(mask,shr(16,v)))))
                    }
                    {
                        let v := mload(add(vb,96))
                        mstore(177600,add(mload(177600),mul(a,and(mask,v))))
                        mstore(177632,add(mload(177632),mul(a,and(mask,shr(16,v)))))
                    }
                }
                let corr := mul(32768, asum)
                let dst := add(0x1020, shl(5, mul(hh, 8)))
                for { let w := 0 } lt(w, 8) { w := add(w, 1) } {
                    s := add(s, packO(mload(add(0x2B500, shl(5, w))), corr, add(dst, shl(5, w))))
                }
            }
            // router: FIRST argmax expert and gate = 2^32 // sum POW2 weights
            function route(l) -> e, gate {
                callRaw(add(103, add(mul(l, 47), 44)), 3, 47, 0x1000, 2080, 0x8000)
                let mx := mload(0x8000)
                for { let i := 1 } lt(i, 128) { i := add(i, 1) } {
                    let v := mload(add(0x8000, shl(5, i)))
                    if sgt(v, mx) { mx := v e := i }
                }
                let sw := 0
                for { let i := 0 } lt(i, 128) { i := add(i, 1) } {
                    let u := shr(10, mul(sub(mx, mload(add(0x8000, shl(5, i)))), 369))
                    sw := add(sw, shr(shr(8, u), mload(add(0x28400, shl(5, and(u, 255))))))
                }
                gate := div(shl(32, 1), sw)
            }
            // raw FFN-up outputs -> down-projection calldata B: t = clamp(u, 0, 32767) + 32768
            function upPack(width) {
                let s := 0
                for { let j := 0 } lt(j, shr(3,width)) { j := add(j, 1) } {
                    let w := 0
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 0))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 0)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 1))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 1)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 2))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 2)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 3))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 3)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 4))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 4)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 5))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 5)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 6))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 6)), t))
                    }
                    {
                        let t := mload(add(0x8000, shl(5, add(shl(3, j), 7))))
                        t := mul(t, sgt(t, 0))
                        if gt(t, 32767) { t := 32767 }
                        t := add(t, 32768)
                        w := or(w, shl(shl(5, sub(7, 7)), t))
                    }
                    s := add(s, w)
                    mstore(add(0x2000, shl(5, add(j, 1))), w)
                }
                mstore(0x2000, shl(7, shr(224, mul(s, 0x100000001000000010000000100000001000000010000000100000001))))
            }
            function addH() {
                for { let i := 0 } lt(i, 512) { i := add(i, 1) } {
                    let o := add(0x4000, shl(5, i))
                    mstore(o, add(mload(o), mload(add(0x8000, shl(5, i)))))
                }
            }
            function addHg(gate) {
                for { let i := 0 } lt(i, 512) { i := add(i, 1) } {
                    let o := add(0x4000, shl(5, i))
                    mstore(o, add(mload(o), sar(16, mul(mload(add(0x8000, shl(5, i))), gate))))
                }
            }
            function lookup(ix,addr) {
                dload(shl(2,ix),8,0x700)
                let start:=shr(224,mload(0x700))
                let size:=sub(shr(224,mload(0x704)),start)
                if or(lt(size,512),gt(size,2560)) {revert(0,0)}
                dload(start,size,addr)
                for {let j:=512} lt(j,size) {j:=add(j,4)} {
                    let word:=mload(add(addr,j))
                    let i:=shr(240,word)
                    if gt(i,511) {revert(0,0)}
                    let o:=add(0x4000,shl(5,i))
                    mstore(o,add(mload(o),signextend(1,shr(224,word))))
                }
            }
            function init(tok,p) {
                for {let a:=0x4000} lt(a,0x8000) {a:=add(a,32)} {mstore(a,0)}
                lookup(tok,0x800)
                lookup(add(p,4096),0x1400)
                for {let i:=0} lt(i,512) {i:=add(i,1)} {
                    let o:=add(0x4000,shl(5,i))
                    mstore(o,add(mload(o),add(signextend(0,byte(0,mload(add(0x800,i)))),signextend(0,byte(0,mload(add(0x1400,i)))))))
                }
            }
            function layers(p,first,lastLayer,need,src,dst) {
                for { let l := first } lt(l,lastLayer) { l := add(l,1) } {
                    let lb := add(103, mul(l, 47))
                    let last := and(eq(l, sub(8, 1)), iszero(need))
                    rmsPack(shl(1, l), 0x1000)
                    // last block at a prompt position: only K and V are needed, skip the contracts holding only q rows
                    let c0 := mul(last, 10)
                    callRaw(add(lb, c0), sub(33, c0), 47, 0x1000, 2080, add(0x8000, shl(5, mul(47, c0))))
                    packQKV(0x30000,iszero(last))
                    compact(dst)
                    if last { break }
                    let sz := shl(11,p)
                    let prefix := mload(0x720)
                    calldatacopy(0x40000,src,prefix)
                    let delta := mload(0x740)
                    let back:=1
                    for {let j:=sz} gt(j,prefix) {} {
                        j:=sub(j,2048)
                        mcopy(add(0x40000,j),sub(dst,mul(back,delta)),2048)
                        back:=add(back,1)
                    }
                    mcopy(add(0x40000,sz),dst,2048)
                    src := add(src,prefix)
                    dst := add(dst,2048)
                    let so := 0
                    for { let hh := 0 } lt(hh, 8) { hh := add(hh, 1) } { so := add(so, av(hh, p, l, softmax(p, scores(hh, p, l)))) }
                    mstore(0x1000, shl(7, so))
                    callRaw(add(lb, 33), 11, 47, 0x1000, 2080, 0x8000)
                    addH()
                    rmsPack(add(shl(1, l), 1), 0x1000)
                    let e, gate := route(l)
                    expert(add(mul(l,128),e))
                    addHg(gate)
                }
            }
            function predict() -> y {
                    rmsPack(shl(1, 8), 0x1000)
                    callRaw(479, 88, 47, 0x1000, 2080, 0x8000)
                    let best := mload(0x8000)
                    for { let i := 1 } lt(i, 4096) { i := add(i, 1) } {
                        let v := mload(add(0x8000, shl(5, i)))
                        if sgt(v, best) { best := v y := i }
                    }
                }
            

            function group(src,outp,limit) -> next,tail {
                let h:=calldataload(src)
                let pos:=and(shr(224,h),65535)
                let first:=byte(4,h)
                let end:=byte(5,h)
                let need:=and(1,byte(6,h))
                let count:=add(1,shr(1,byte(6,h)))
                if or(gt(add(pos,count),limit),or(iszero(lt(first,end)),gt(end,8))) {revert(0,0)}
                let has:=lt(end,8)
                let n:=sub(end,first)
                let pitch:=add(32,add(shl(14,has),shl(11,n)))
                mstore(0x720,shl(11,pos))
                mstore(0x740,pitch)
                let history:=add(add(5,src),mul(count,add(2,shl(11,iszero(iszero(first))))))
                next:=add(history,mul(shl(11,pos),sub(n,and(iszero(need),eq(end,8)))))
                if gt(next,calldatasize()) {revert(0,0)}
                for {let j:=0} lt(j,count) {j:=add(j,1)} {
                    let tok:=shr(240,calldataload(src))
                    if gt(tok,4095) {revert(0,0)}
                    src:=add(src,add(2,mul(5,iszero(j))))
                    switch first
                    case 0 {init(tok,add(pos,j))}
                    default {
                        for {let dst:=0x4000} lt(dst,0x8000) {dst:=add(dst,32)} {
                            mstore(dst,signextend(3,shr(224,calldataload(src))))
                            src:=add(src,4)
                        }
                    }
                    layers(add(pos,j),first,end,need,history,add(add(outp,32),shl(14,has)))
                    let y:=65535
                    if and(eq(end,8),need) {y:=predict()}
                    mstore(outp,y)
                    if has {mcopy(add(outp,32),0x4000,16384)}
                    outp:=add(outp,pitch)
                }
                tail:=outp
            }
            let bound:=shr(240,calldataload(0))
            if or(iszero(bound),or(gt(bound,512),lt(calldatasize(),9))) {revert(0,0)}
            dload(2463824,1024,0x28000)
            for {let f:=0} lt(f,256) {f:=add(f,1)} {mstore(add(0x28400,shl(5,f)),shr(224,mload(add(0x28000,shl(2,f)))))}
            let dst:=add(0x40000,shl(11,bound))
            let at:=2
            let ptr:=dst
            for {} lt(at,calldatasize()) {} { at,ptr:=group(at,ptr,bound) }
            return(dst,sub(ptr,dst))
        }
    }
}
