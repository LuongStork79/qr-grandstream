package vn.clgcom.qrkho;

import java.text.Normalizer;
import java.util.*;
import java.util.regex.Pattern;

final class Labels {
    private static final Pattern MAC = Pattern.compile("(?i)^(?:MAC(?:\\s*ADDRESS)?\\s*[:=]\\s*)?((?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}|[0-9a-f]{12})$");
    private static final Pattern SN_PREFIX = Pattern.compile("(?i)^(?:S/N|SN|SERIAL(?:\\s*NUMBER)?)\\s*[:=]\\s*");
    private static final Pattern PWD_PREFIX = Pattern.compile("(?i)^(?:PWD|PASSWORD|WI[- ]?FI\\s+PASSWORD)\\s*[:=]\\s*");
    private static final Pattern SN = Pattern.compile("^[A-Z0-9][A-Z0-9-]{3,24}$");
    private static final Pattern PROJECT = Pattern.compile("^[\\p{L}\\p{N}][\\p{L}\\p{M}\\p{N} ._()/&-]{0,79}$");
    private static final Pattern TOKEN = Pattern.compile("^[A-Za-z0-9_-]{43}$");
    static String project(String raw) {
        String value = Normalizer.normalize(raw.trim(), Normalizer.Form.NFC);
        return PROJECT.matcher(value).matches() ? value : null;
    }
    static String projectKey(String value) {
        return Normalizer.normalize(value, Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
    }
    static boolean token(String token) { return TOKEN.matcher(token).matches(); }
    static String mac(String raw) {
        if(raw == null) return null;
        java.util.regex.Matcher m = MAC.matcher(raw.trim());
        if(!m.matches()) return null;
        String digits = m.group(1).replace(":", "").replace("-", "").toUpperCase(Locale.ROOT);
        if(digits.equals("000000000000") || digits.equals("FFFFFFFFFFFF")) return null;
        StringBuilder b = new StringBuilder();
        for(int n=0; n<12; n+=2) { if(n>0)b.append(':'); b.append(digits,n,n+2); }
        return b.toString();
    }
    static String serial(String raw) {
        if(raw == null || PWD_PREFIX.matcher(raw).find()) return null;
        String value = SN_PREFIX.matcher(raw.trim()).replaceFirst("").toUpperCase(Locale.ROOT);
        return SN.matcher(value).matches() ? value : null;
    }
    static String password(String raw) {
        if(raw == null || SN_PREFIX.matcher(raw).find()) return null;
        String value = PWD_PREFIX.matcher(raw).replaceFirst("");
        if(value.isEmpty() || value.length()>128 || value.chars().anyMatch(Character::isISOControl)) return null;
        return value;
    }
    static final class Layout {
        final int mac, serial;
        Layout(int mac,int serial) { this.mac=mac; this.serial=serial; }
        int pwd() { return 3-mac-serial; }
        String encode() { return mac + ":" + serial; }
        static Layout parse(String value) {
            if(value==null || !value.matches("[012]:[012]")) return null;
            int m=value.charAt(0)-'0',s=value.charAt(2)-'0'; return m==s ? null : new Layout(m,s);
        }
    }
    static final class Fields {
        final String mac, serial, pwd;
        Fields(String mac,String serial,String pwd){this.mac=mac;this.serial=serial;this.pwd=pwd;}
    }
    static int macSlot(List<String> codes){
        int possible=-1, tagged=-1,matches=0,tags=0;
        for(int i=0;i<codes.size();i++) if(mac(codes.get(i))!=null){
            possible=i; matches++;
            if(codes.get(i).trim().toUpperCase(Locale.ROOT).startsWith("MAC")) { tagged=i;tags++; }
        }
        if(tags==1)return tagged;
        return matches==1?possible:-1;
    }
    static Layout suggest(List<String> codes) {
        if(codes.size()!=3||new HashSet<>(codes).size()!=3)return null;
        int m=macSlot(codes); if(m<0)return null;
        for(int i=0;i<3;i++)if(i!=m&&SN_PREFIX.matcher(codes.get(i)).find())return new Layout(m,i);
        for(int i=0;i<3;i++)if(i!=m&&PWD_PREFIX.matcher(codes.get(i)).find())return new Layout(m,3-m-i);
        for(int i=0;i<3;i++)if(i!=m && serial(codes.get(i))!=null)return new Layout(m,i);
        return null;
    }
    static Fields unpack(List<String> codes, Layout layout){
        if(layout==null||codes.size()!=3||new HashSet<>(codes).size()!=3||macSlot(codes)!=layout.mac)return null;
        String m=mac(codes.get(layout.mac)),s=serial(codes.get(layout.serial)),p=password(codes.get(layout.pwd()));
        if(m==null||s==null||p==null||m.equals(mac(s))||m.equals(mac(p))||s.equalsIgnoreCase(p)) return null;
        return new Fields(m,s,p);
    }
    static final class Gate {
        private List<String> last=new ArrayList<>(), handled=new ArrayList<>();
        private int seen, absent;
        List<String> frame(List<String> values) {
            if(!handled.isEmpty()){
                if(Collections.disjoint(handled,values)){
                    if(++absent>=3){handled.clear();absent=0;}
                }else absent=0;
            }
            if(values.size()!=3||new HashSet<>(values).size()!=3){seen=0;last.clear();return null;}
            if(last.equals(values))seen=Math.min(2,seen+1);
            else {last=new ArrayList<>(values);seen=1;}
            if(seen<2||handled.equals(values))return null;
            handled=new ArrayList<>(values); absent=0;
            return new ArrayList<>(values);
        }
        void reset(){last.clear();handled.clear();seen=0;absent=0;}
    }
}
