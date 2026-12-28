// Static byte rANS with a 16-bit probability scale. Caller supplies validated frequency tables.
#include <stdint.h>
#include <stddef.h>
#define L (1u<<23)
size_t encode(const uint8_t *src, size_t n,const uint32_t *cdf, uint8_t *out){
 uint32_t x=L;
 size_t p=0;
 while(n){
  unsigned k=src[--n], offset=cdf[k], f=cdf[k+1]-offset;
  if(!f)return 0;
  while(x>=32768u*f){out[p++]=x;x>>=8;}
  x=((x/f)<<16)+(x%f)+offset;
 }
 for(int i=0;i<4;i++){out[p++]=x;x>>=8;}
 return p;
}
int decode(const uint8_t *src,size_t m, const uint32_t *cdf, uint8_t *out, size_t n){
 if(m<4)return 0;
 uint8_t sym[65536];
 for(unsigned k=0;k<256;k++)for(unsigned j=cdf[k];j<cdf[k+1];j++)sym[j]=k;
 uint32_t x=0;
 for(int i=0;i<4;i++)x=(x<<8)|src[--m];
 for(size_t i=0;i<n;i++){
  unsigned r=x&65535,k=sym[r];
  out[i]=k;
  x=(cdf[k+1]-cdf[k])*(x>>16)+r-cdf[k];
  while(x<L){if(!m)return 0;x=(x<<8)|src[--m];}
 }
 return m==0&&x==L;
}
