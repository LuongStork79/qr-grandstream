package vn.clgcom.qrkho;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import java.time.Instant;
import java.util.*;

final class Store extends SQLiteOpenHelper {
    static final String[] FIELDS={"id","project","pkey","mac","serial","box","epoch","sent","clash"};
    Store(Context context){super(context.getApplicationContext(),"clg_inventory.sqlite",null,1);}
    @Override public void onCreate(SQLiteDatabase db){
        db.execSQL("CREATE TABLE inventory (id INTEGER PRIMARY KEY, project TEXT NOT NULL, pkey TEXT NOT NULL, mac TEXT NOT NULL, serial TEXT NOT NULL, box TEXT, epoch INTEGER NOT NULL, sent TEXT, clash TEXT, UNIQUE(pkey,mac))");
        db.execSQL("CREATE INDEX idx_project_epoch ON inventory(pkey,epoch DESC)");
    }
    @Override public void onUpgrade(SQLiteDatabase db,int old,int next){throw new IllegalStateException("Unknown database schema");}
    static final class Row {
        final long id,epoch;
        final String project,key,mac,serial,box,sent,conflict;
        Row(Cursor r){
            id=r.getLong(0);project=r.getString(1);key=r.getString(2);mac=r.getString(3);serial=r.getString(4);
            box=r.getString(5);epoch=r.getLong(6);sent=r.getString(7);conflict=r.getString(8);
        }
        String time(){return Instant.ofEpochSecond(epoch).toString();}
        String state(String endpoint){
            if(endpoint.isEmpty())return "Chỉ lưu máy";
            if(endpoint.equals(conflict))return "Trùng trên Sheet";
            if(endpoint.equals(sent))return "Đã gửi";
            return "Chờ gửi";
        }
        String password()throws Exception{return box==null?null:Vault.reveal(box,"pwd:"+key+"|"+mac);}
    }
    boolean exists(String project,String mac){
        try(Cursor r=getReadableDatabase().query("inventory",new String[]{"id"},"pkey=? AND mac=?",new String[]{Labels.projectKey(project),mac},null,null,null,"1")){return r.moveToFirst();}
    }
    boolean insert(String project,Labels.Fields values)throws Exception{
        if(exists(project,values.mac))return false;
        String key=Labels.projectKey(project);
        ContentValues c=new ContentValues();c.put("project",project);c.put("pkey",key);c.put("mac",values.mac);c.put("serial",values.serial);
        if(values.pwd!=null&&!values.pwd.isEmpty())c.put("box",Vault.protect(values.pwd,"pwd:"+key+"|"+values.mac));
        c.put("epoch",Instant.now().getEpochSecond());
        return getWritableDatabase().insertWithOnConflict("inventory",null,c,SQLiteDatabase.CONFLICT_IGNORE)!=-1L;
    }
    List<Row> rows(String project){
        List<Row> rows=new ArrayList<>();
        try(Cursor c=getReadableDatabase().query("inventory",FIELDS,"pkey=?",new String[]{Labels.projectKey(project)},null,null,"epoch DESC,id DESC")){
            while(c.moveToNext())rows.add(new Row(c));
        }
        return rows;
    }
    List<Row> pending(String endpoint,int limit){
        List<Row> rows=new ArrayList<>();
        try(Cursor c=getReadableDatabase().query("inventory",FIELDS,"COALESCE(sent,'')<>? AND COALESCE(clash,'')<>?",new String[]{endpoint,endpoint},null,null,"id ASC",Integer.toString(limit))){
            while(c.moveToNext())rows.add(new Row(c));
        }
        return rows;
    }
    void processed(long id,String endpoint, boolean conflict){
        ContentValues c=new ContentValues(); c.put(conflict?"clash":"sent",endpoint);
        if(!conflict)c.putNull("clash");
        getWritableDatabase().update("inventory",c,"id=?",new String[]{Long.toString(id)});
    }
    List<String> projects(){
        List<String> names=new ArrayList<>();
        try(Cursor c=getReadableDatabase().rawQuery("SELECT project FROM inventory GROUP BY pkey ORDER BY project",null)){
            while(c.moveToNext())names.add(c.getString(0));
        }
        return names;
    }
}
